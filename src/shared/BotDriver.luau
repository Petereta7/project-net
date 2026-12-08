--!strict
--!native
-- BotDriver (T-098): the bot body, shared by the headless sim (tests/MatchSim) and the game (BotService), so the
-- sim's numbers come from the same code the game runs. Pure: everything a driver does differently (stamina
-- bookkeeping, sending, recording, the serve toss) goes through an `Adapter` of hooks, built once per body by
-- its driver.
--
-- Step 1: `stepBody`, one frame [gPrev, g] of a body: land / fly an arc, run a dive, move toward the task's goal
-- (or run up), start the jump charge, take off, dive, toss, start / expire the touch press.
--
-- Step 2: `commitAim`, A-054's aim commit of one hitter whose attack is due (BotBrain.aimCommitDue): the cell it
-- picks from what it sees then, through an `AimAdapter`.
--
-- Step 3: `commitCheck`, T-090's defence commit: once per set, BotBrain.commitDelay after the defending team first
-- sees an attacker take off under it, the team reads the hitter and commits (block cover / cells / pre-dive),
-- through a `CheckAdapter`.
--
-- Step 4: `replan`, the plan on every new ball: each team's BotBrain.assign on the live ball, and which bodies take
-- the new task (not the server, not a pre-dive kept inside the reaction, not a busy body given a base), through a
-- `PlanAdapter`.
--
-- Step 6 (T-090 part 9, A-056): `blockReaim`, every Bot.BlockReaimEvery (by level) while a set is live, the defending
-- team re-reads the visible attack (BotBrain.blockReread) and each blocker still on the ground before its charge moves
-- its spot along the net, a reaction + VirtualLatency later and only as far as it can shuffle by the charge start,
-- through a `ReaimAdapter`. The take-off time and charge stay the plan's.
--
-- Where the two old copies differed, this is what both drivers now do (one rule each, the game's, which is the one
-- the planner already assumes):
--   * speeds / charge time / run threshold: Tune.get (the sim used Config, so a Tune override never reached it);
--   * a take-off keeps the run-up's horizontal speed only if it's a running jump (`task.running` or
--     JumpMath.isRunning); a walking or standing jump goes straight up (BotBrain.attackPlan's `hvel` rule);
--   * `vel` = the arc's horizontal speed in the air, zero in a dive, and the speed actually moved when the net pins
--     a ground step (step 4; it was the asked speed);
--   * a dive needs the stamina for it (adapter.diveAllowed), and never starts in the air;
--   * a dive's root stays at standing height;
--   * the aim commit's contact window (BotBrain.commitContactTimes) is one *frame* of the driver (adapter.frameDt);
--     the game used a fixed 1/60;
--   * the defence commit's delay is the defending team's level (the sim used one level for both teams), it needs a
--     body on the defending team, and it never retasks a passive body (both no-ops in the sim's 6v6 rows);
--   * the replan builds each team's world at that team's level (the sim built one world for both), with `prev` = every
--     body's task just before that team plans; a team with no body doesn't plan; a passive body is never retasked;
--     the Stillpoint draw on an attack task happens only when the body takes it (adapter.stillpoint).
--
-- T-108 part 3a (A-073): PlanAdapter / CheckAdapter / ReaimAdapter take an optional `scope(team, fn)`. Each team's
-- part of a step (from the first read of that team's state or Tune to its last hook call) runs inside it when it is
-- set: the sim sets it to Tune.withOverrides(params[team], fn), so each team plans with its own bot params. No logic
-- change; BotService doesn't set it.

local BotBrain = require("./BotBrain")
local BotLimits = require("./BotLimits")
local BotTeam = require("./BotTeam")
local Config = require("./Config")
local Court = require("./Court")
local DiveMath = require("./DiveMath")
local JumpMath = require("./JumpMath")
local TouchMath = require("./TouchMath")
local StillpointMath = require("./StillpointMath")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")

local BotDriver = {}

local STAND = BotBrain.STANDING_Y
-- studs: a bot's root never comes closer than this to the net plane (never crosses). T-128: the net wall's body clear
-- (Config.Court.NetWall.BodyClear), where a player's body is stopped by the wall (was 0.3).
BotDriver.NET_MARGIN = Court.netClear()

type Task = BotBrain.Task

export type Air = {
	t0: number,
	start: Vector3,
	hvel: Vector3,
	vy0: number,
	landAt: number,
	run: boolean?, -- T-241: a running jump (its own float, BotBrain.cut(true)); nil = standing
	block: boolean,
	spike: boolean,
	-- T-104: the measured air control (JumpMath.carry): hvel is kept until `hold` s after take-off, then steers to 0
	-- at `accel`. nil = the input is held the whole flight (hvel kept).
	hold: number?,
	accel: number?,
	-- T-104 part 2: the block glide (GDD 3.7): A / D held from `from` s after take-off (the lean, instant), steering
	-- toward `target` from `at` = from + Bot.AirInputDelay (the move). Ascending. nil = no glide (the hold / accel
	-- model above). The first entry of a glided arc with a hold is that release (side 0, target 0).
	steer: { AirSteer }?,
}

export type AirSteer = { from: number, at: number, side: number, target: Vector3 }

-- T-104: an arc's flat offset from its take-off root and its flat velocity `tau` s after take-off (JumpMath.carry).
-- Every reader of a bot's arc (the driver, the sim, BotService, AttackProbe) goes through this.
function BotDriver.airCarry(
	air: { hvel: Vector3, hold: number?, accel: number?, steer: { AirSteer }? },
	tau: number
): (Vector3, Vector3)
	local steer = air.steer
	if steer then
		return JumpMath.steer(air.hvel, tau, steer :: any, Tune.get("Bot.AirAccel"))
	end
	return JumpMath.carry(air.hvel, tau, air.hold, air.accel)
end

-- T-104 part 2: the held glide side (-1 / 0 / 1) `tau` s after take-off and since when (tau of its press; nil when
-- 0): the lean of a block arc. 0 on the ground, before the first press, after the landing, and on a non-block arc.
function BotDriver.airLeanSince(
	air: { block: boolean, landAt: number, steer: { AirSteer }? },
	tau: number
): (number, number?)
	local steer = air.steer
	if not steer or not air.block or tau < 0 or tau >= air.landAt then
		return 0, nil
	end
	local side, since = 0, nil :: number?
	for _, s in steer do
		if s.from > tau then
			break
		end
		side, since = s.side, s.from
	end
	if side == 0 then
		return 0, nil
	end
	return side, since
end

function BotDriver.airLean(air: { block: boolean, landAt: number, steer: { AirSteer }? }, tau: number): number
	return (BotDriver.airLeanSince(air, tau))
end

-- T-104 part 2: a block arc's glide as a freeze payload carries it (Types.FreezeDefender lean / steer) at game time
-- `t`: the lean held at t, and the steer targets still to come relative to t (seconds after t; the target in force at
-- t first, at 0), so the map moves the root exactly as the arc does (no new read after the contact: the steer is
-- fixed by then). (0, nil) with no glide and no release.
-- T-218 (A-203): a released arc that never glided (hold + accel, no steer) is read as the list steerAir would start
-- with, its release alone ({ at = hold, target = 0 }), through the same loop: the map brakes it at Bot.AirAccel as
-- airCarry does (JumpMath.carry's release = JumpMath.steer's single zero target from hold).
function BotDriver.glideView(air: Air, t: number): (number, { { at: number, target: Vector3 } }?)
	local steer: { { at: number, target: Vector3 } }? = air.steer :: any
		or (if air.hold and air.accel then { { at = air.hold, target = Vector3.zero } } else nil)
	if not steer then
		return 0, nil
	end
	local tau = t - air.t0
	local out: { { at: number, target: Vector3 } } = {}
	local current: Vector3? = nil
	for _, s in steer do
		if s.at <= tau then
			current = s.target
		else
			table.insert(out, { at = s.at - tau, target = s.target })
		end
	end
	if current then
		table.insert(out, 1, { at = 0, target = current })
	end
	return BotDriver.airLean(air, tau), out
end

-- T-104 part 2: the side the arc's input holds now (its last steer entry, pressed or still on its way).
local function heldSide(air: Air): number
	local steer = air.steer
	return if steer and #steer > 0 then steer[#steer].side else 0
end

-- T-104 part 2: hold glide side `side` from game time `g` on the block arc `air` of a body facing `facing`: the lean at
-- once, the move one input frame later toward side x the player's right x Movement.WalkSpeed (the player's air
-- speed without sprint; part 0's model, so never faster). The target is along the net (Z) only, so the root's X (its
-- distance to the net plane) never changes. Returns false (no change) when that side is already held.
function BotDriver.steerAir(air: Air, g: number, side: number, facing: Vector3): boolean
	if side == heldSide(air) then
		return false
	end
	local list: { AirSteer } = air.steer or {}
	if not air.steer then
		local hold = air.hold
		if hold and air.accel then
			table.insert(list, { from = hold, at = hold, side = 0, target = Vector3.zero })
		end
		air.steer = list
	end
	local from = math.max(g - air.t0, 0)
	-- R-137: a new press supersedes every entry that hasn't started before it (e.g. the take-off release at
	-- hold = AirInputDelay under a take-off glide from 0), so the list stays ascending by `from`: airLeanSince and
	-- JumpMath.steer read it in order.
	for i = #list, 1, -1 do
		if list[i].from >= from then
			table.remove(list, i)
		end
	end
	local right = facing:Cross(Vector3.yAxis)
	local along = Vector3.new(0, 0, if right.Z >= 0 then 1 else -1) -- the net's direction on the player's right
	table.insert(list, {
		from = from,
		at = from + Tune.get("Bot.AirInputDelay"),
		side = side,
		target = along * (side * Tune.get("Movement.WalkSpeed")),
	})
	return true
end

-- T-104 part 2: how well a block box covers the point `c` (studs; the smaller of its in-box margins across the
-- width and the height in the box's own frame, > 0 = inside, the ball's radius not counted). `lean` = the held side.
function BotDriver.boxMargin(root: Vector3, facing: Vector3, lean: number, c: Vector3, mult: number): number
	local box, size = TouchMath.blockBox(CFrame.lookAt(root, root + facing), mult, lean)
	local l = box:PointToObjectSpace(c)
	return math.min(size.X / 2 - math.abs(l.X), size.Y / 2 - math.abs(l.Y))
end

-- T-104 part 2: the glide choice of a blocker in the air at `g` (GDD 3.7, a situational choice): for each of stay
-- square (0), glide + lean left (-1) and right (+1), held from now to the read crossing `crossAt`, the box margin
-- (boxMargin) of the read crossing point `cross` at that time. Square while its margin is at least Bot.GlideKeep;
-- else the side whose margin beats square's by more than Bot.GlideGain (ties: the side held now, then -1). Returns
-- (side, margin of square, of -1, of +1); side nil = no decision (the crossing is past or after the landing).
function BotDriver.glideSide(
	air: Air,
	facing: Vector3,
	g: number,
	cross: Vector3,
	crossAt: number,
	mult: number
): (number?, number, number, number)
	local tau = crossAt - air.t0
	if crossAt <= g or tau >= air.landAt then
		return nil, 0, 0, 0
	end
	local margins: { [number]: number } = {}
	for _, side in { 0, -1, 1 } do
		local copy = table.clone(air)
		copy.steer = if air.steer then table.clone(air.steer :: { AirSteer }) else nil
		BotDriver.steerAir(copy, g, side, facing)
		margins[side] = BotDriver.boxMargin(BotDriver.airRoot(copy, tau), facing, side, cross, mult)
	end
	local m0, mL, mR = margins[0], margins[-1], margins[1]
	if m0 >= Tune.get("Bot.GlideKeep") then
		return 0, m0, mL, mR
	end
	local gain = Tune.get("Bot.GlideGain")
	local held = heldSide(air)
	local best, bestM = 0, m0 + gain
	for _, side in { held, -1, 1 } do
		if side ~= 0 and margins[side] > bestM then
			best, bestM = side, margins[side]
		end
	end
	return best, m0, mL, mR
end

-- T-104: the root `tau` s after take-off (clamped to the flight; on the floor once landed).
function BotDriver.airRoot(
	air: {
		start: Vector3,
		hvel: Vector3,
		vy0: number,
		landAt: number,
		run: boolean?,
		hold: number?,
		accel: number?,
		steer: { AirSteer }?,
	},
	tau: number
): Vector3
	local t = math.clamp(tau, 0, air.landAt)
	local off = BotDriver.airCarry(air, t)
	local y = if tau >= air.landAt then STAND else STAND + BotBrain.rise(air.vy0, t, air.run)
	local x = air.start.X + off.X
	if air.start.X ~= 0 then
		-- T-128: the net wall stops the body on its own side (the take-off's side) in the air too
		x = Court.clampOwnSide(x, if air.start.X > 0 then 1 else -1)
	end
	return Vector3.new(x, y, air.start.Z + off.Z)
end

export type Dive = { at: number, dir: Vector3, start: Vector3, used: boolean }

export type Press = { kind: string, from: number, untilT: number }

-- The fields the driver reads and writes. Each driver's own body type has these (same types) plus its own.
export type Body = {
	pos: Vector3,
	prevPos: Vector3,
	vel: Vector3,
	facing: Vector3,
	side: number,
	air: Air?,
	lastAir: Air?,
	chargeFrom: number?,
	spikeFrom: number?,
	blockHeld: boolean,
	stance: boolean,
	dive: Dive?,
	press: Press?,
	task: Task?,
	passive: boolean,
	debugVel: { v: Vector3, untilT: number }?,
	debugJump: { at: number, charge: number, block: boolean, running: boolean }?,
	-- T-173: the task facing under this body's aim turn (Bot.AimTurn; set by the air step on an attack with a commit and by
	-- a turned ground / rest write). The next air step on another task gives that task's facing; the first step with no
	-- task (rally over, passive) restores this one. Never set at flag 0.
	aimBase: Vector3?,
	-- R-210: the live trajectory this body left to a human (the game's yieldToHuman stamps the table); while that ball is
	-- live the body is no reflex candidate for it (A-047). A new ball is a new table, so it clears itself. nil = none.
	yieldedBall: Trajectory.Trajectory?,
}

export type Takeoff = { charge: number, running: boolean, block: boolean, spike: boolean, vy0: number }

export type Adapter = {
	staminaValue: () -> number, -- for the sprint decision
	stamina: (dt: number, g: number, sprinting: boolean) -> (), -- once per stepped frame
	jumpCharge: (charge: number, g: number) -> number, -- the charge actually used (stamina)
	diveAllowed: (g: number) -> boolean, -- spends the dive's stamina when it returns true
	takeoff: (g: number, info: Takeoff) -> (), -- after b.air is set
	landed: (air: Air, held: boolean, g: number) -> (), -- after the body is back on the floor
	grounded: (g: number) -> (), -- after a ground move
	dove: (g: number, predive: boolean) -> (), -- after b.dive is set
	toss: (task: Task, g: number) -> (), -- task.kind == "serve" and g >= task.tossAt
	pressAllowed: (task: Task, kind: string, g: number) -> boolean,
	pressed: (kind: string, g: number) -> (), -- after b.press is set
	pressExpired: (kind: string) -> (),
	finish: (g: number) -> (), -- end of every stepped frame
}

function BotDriver.bufferOf(kind: string): number
	if kind == "Receive" then
		return Tune.get("Receive.BufferTime")
	elseif kind == "Set" then
		return Tune.get("Set.BufferTime")
	elseif kind == "Serve" then
		return Tune.get("Serve.BufferTime")
	end
	return Tune.get("Spike.BufferTime")
end

-- The ground velocity toward `goal` (due at `goalAt`): the speed that arrives on time, capped at walk speed, or at
-- sprint speed when the trip needs more than 0.9 x walk and there's stamina; bump stance caps it at the stance speed
-- (the rule is BotBrain.motion.speed, the planner's model).
function BotDriver.moveToward(
	pos: Vector3,
	goal: Vector3,
	goalAt: number,
	g: number,
	dt: number,
	stamina: number,
	stance: boolean
): Vector3
	local to = Vector3.new(goal.X - pos.X, 0, goal.Z - pos.Z)
	local dist = to.Magnitude
	if dist <= 1e-4 then
		return Vector3.zero
	end
	local need = dist / math.max(goalAt - g, dt)
	return to.Unit * math.min(dist / dt, BotBrain.motion.speed(need, stamina, stance)) -- R-063 + R-069: one model
end

-- R-131: the release a take-off uses: the given one, else 0 (let go at take-off) for a running jump that isn't the jump
-- serve, else nil (held all flight: a standing jump has no carry to hold, the jump serve plans its held run).
function BotDriver.airReleaseAt(release: number?, run: boolean, jumpServe: boolean): number?
	if release ~= nil then
		return release
	end
	return if run and not jumpServe then 0 else nil
end

-- Take off now with `charge` (before stamina). `running` = the plan says run-up; a fast enough ground speed counts too.
-- T-104: `release` = s after take-off the move input is let go (the task's airRelease; nil = held all flight).
-- R-131: every running jump (by plan or by speed) except the jump serve lets go at take-off when no release is given,
-- so its carry is at most JumpMath.carryTotal(speed, AirInputDelay, AirAccel) (~2.2 studs at sprint speed), never the
-- whole-flight carry that took a hitter into the net. The jump serve (`jumpServe`) keeps its input held all flight.
function BotDriver.takeOff(
	b: Body,
	a: Adapter,
	g: number,
	charge: number,
	running: boolean,
	block: boolean,
	spike: boolean,
	release: number?,
	jumpServe: boolean?
): Air
	local h = Vector3.new(b.vel.X, 0, b.vel.Z)
	local run = running or JumpMath.isRunning(h.Magnitude, Tune.get("Jump.RunSpeedThreshold"))
	release = BotDriver.airReleaseAt(release, run, jumpServe == true)
	local used = a.jumpCharge(charge, g)
	local vy0 = BotBrain.launchVy(used, run)
	local air: Air = {
		t0 = g,
		start = b.pos,
		hvel = if run then h else Vector3.zero,
		vy0 = vy0,
		landAt = BotBrain.airTime(vy0, run),
		run = run,
		block = block,
		spike = spike,
		hold = if release then release + Tune.get("Bot.AirInputDelay") else nil,
		accel = if release then Tune.get("Bot.AirAccel") else nil,
	}
	b.air = air
	b.lastAir = air
	b.chargeFrom = nil
	b.stance = false
	b.spikeFrom = if spike then g else nil
	b.blockHeld = block
	a.takeoff(g, { charge = used, running = run, block = block, spike = spike, vy0 = vy0 })
	return air
end

local function stepAir(b: Body, a: Adapter, air: Air, g: number)
	local tau = g - air.t0
	if tau >= air.landAt then
		b.pos = BotDriver.airRoot(air, air.landAt)
		local held = b.blockHeld
		b.air = nil
		b.spikeFrom = nil
		b.blockHeld = false
		local press = b.press
		if press and press.kind == "Spike" then
			b.press = nil
		end
		a.landed(air, held, g)
		local _, hv = BotDriver.airCarry(air, air.landAt)
		b.vel = hv
		return
	end
	b.pos = BotDriver.airRoot(air, tau)
	local _, hv = BotDriver.airCarry(air, tau)
	b.vel = hv
end

-- T-173: the facing task `task` gives at game time g: its flat facing (else `fallback`), turned toward the committed
-- aim for an attack (BotBrain.aimTurnFacing; flag 0 / no commit = the facing itself). Also returns the unturned facing.
local function taskFacing(task: Task, fallback: Vector3, g: number): (Vector3, Vector3)
	local base = TouchMath.flatUnit(task.facing) or fallback
	if task.kind == "attack" then
		return BotBrain.aimTurnFacing(base, task.aimCommit, g), base
	end
	return base, base
end

-- T-173: a grounded / resting body faces its task (turned toward the aim for an attack) and remembers the unturned
-- facing while the turn shows (flag 0: the facing is the task's, nothing remembered).
local function faceTask(b: Body, task: Task, g: number)
	local f, base = taskFacing(task, b.aimBase or b.facing, g)
	b.facing = f
	b.aimBase = if f ~= base then base else nil
end

-- T-173 (Architect nit 4:59 AM Dec 4): a body with no task (rally over, passive) that is still aim-turned faces its
-- unturned facing again on its first step, instead of keeping the turn until its next task (class D).
local function unturn(b: Body)
	local base = b.aimBase
	if base then
		b.facing = base
		b.aimBase = nil
	end
end

-- T-173: in the air nothing else writes the facing, and the commit (AimCommit s before the contact) lands after the
-- take-off on most spikes, so the arc step turns an attack with a commit; on any other task the first air step
-- after a turn gives that task's facing back (class D). Flag 0 writes nothing (bit for bit).
local function airFacing(b: Body, g: number)
	local task = if b.passive then nil else b.task
	if task and task.kind == "attack" and task.aimCommit and Tune.get("Bot.AimTurn") ~= 0 then
		local f, base = taskFacing(task, b.aimBase or b.facing, g)
		b.facing = f
		b.aimBase = base
	elseif task then
		if b.aimBase then
			b.aimBase = nil
			b.facing = TouchMath.flatUnit(task.facing) or b.facing
		end
	else
		unturn(b)
	end
end

-- One ground piece [t0, t1] of a frame: the velocity the task asks for at t0 (run-up, standing charge, or toward the
-- goal due at goalAt, judged from t1 as the whole-frame step did), the net pin, the move. Returns the speed.
local function groundPiece(b: Body, a: Adapter, task: Task?, dv: boolean, t0: number, t1: number): number
	local dt = t1 - t0
	if dt <= 0 then
		return 0
	end
	local v = Vector3.zero
	local slowedStep, slowedVel = nil :: Vector3?, nil :: Vector3?
	if dv then
		v = (b.debugVel :: { v: Vector3, untilT: number }).v
	elseif task then
		local standingCharge = task.jumpAt ~= nil and b.chargeFrom ~= nil and not task.running
		-- R-117: the run-up is the approach to a take-off still ahead. A body that landed with its spent attack task (the
		-- next ball was planned while it was in the air; a busy body keeps its task for a base) walks to the plan's goal
		-- (its run-up start) instead of sprinting on into the net and standing pinned there until the next ball.
		local runUp = task.running
			and task.runFrom
			and t0 >= task.runFrom
			and (task.jumpAt ~= nil or Tune.get("Bot.RunUpEndsAtTakeoff") < 0.5)
		if runUp then
			local sprint = Tune.get("Movement.SprintSpeed")
			local cf = b.chargeFrom
			if cf and task.jumpAt ~= nil and BotBrain.chargeSlowOn() then
				-- T-253 part B slice 5: holding the jump charge slows the run-up as it slows a player (the cap x
				-- JumpMath.chargeSlow from the press). The piece moves by the cap's exact integral over it (frame-rate
				-- free: full sprint before the press, BotBrain.slowTravel after it) and ends at the cap's speed (the
				-- take-off's flat velocity). It still reports the sprint (the key is held: sprint stamina, no regen).
				local full = math.max(math.min(t1, cf) - t0, 0)
				local slowed = BotBrain.slowTravel(math.max(t1 - cf, 0))
					- BotBrain.slowTravel(math.max(t0 - cf, 0))
				slowedStep = b.facing * (sprint * (full + slowed))
				slowedVel = b.facing
					* (sprint * JumpMath.chargeSlow(t1 - cf, Tune.get("Jump.ChargeSlowPerFrame")))
			end
			v = b.facing * sprint
		elseif not standingCharge then
			v = BotDriver.moveToward(b.pos, task.goal, task.goalAt, t1, dt, a.staminaValue(), b.stance)
		end
	end
	local p = b.pos + (slowedStep or v * dt)
	if slowedVel then
		v = slowedVel
	end
	if p.X * b.side < BotDriver.NET_MARGIN then
		p = Vector3.new(b.side * BotDriver.NET_MARGIN, p.Y, p.Z) -- bots never cross to the other court (T-128 net wall)
		-- pinned at the net: report the speed it actually moved, not the one it asked for (a running take-off and
		-- every view read `vel`)
		v = Vector3.new((p.X - b.pos.X) / dt, 0, v.Z)
	end
	b.pos = Vector3.new(p.X, STAND, p.Z)
	b.vel = v
	if slowedStep then
		return Tune.get("Movement.SprintSpeed")
	end
	return v.Magnitude
end

-- T-104 (found by the sim's new net-plane invariant): a dive's lunge root is pinned at the net margin like a ground
-- step, so a pre-dive toward the net never carries the body across it (it had no pin; seed 8510 crossed to X +0.08).
-- R-153: at the lowered dive root (BotBrain.diveY), where a diving player's root is.
local function lungeRoot(b: Body, p: Vector3): Vector3
	local x = if p.X * b.side < BotDriver.NET_MARGIN then b.side * BotDriver.NET_MARGIN else p.X
	return Vector3.new(x, BotBrain.diveY(), p.Z)
end

-- R-066 step 3: the instant inside the frame (gPrev, g] at which a planned action happens: its planned time, or the
-- frame's start when that time has already passed (a late task acts as early as this frame allows). nil = not in this
-- frame yet.
function BotDriver.instant(planned: number?, gPrev: number, g: number): number?
	if planned == nil or planned > g then
		return nil
	end
	return math.max(planned, gPrev)
end

-- T-096 part 3 slice 2a (the flag-1 invariant from slice 1, seed 8538) + R-147 item 2: a jump charge, once started,
-- ends in a take-off, as a player's Space does (GDD 3.3 has no cancel). It is stale (released without a jump) only
-- when the body has no take-off left to carry it to: no task (a Stillpoint pick makes the defenders passive and clears
-- their tasks; a passive body's task reads as nil) or a task with no take-off (a safety net: BotDriver.replan no
-- longer gives a charging body a non-jump task). A retimed / replaced take-off keeps the charge already held (no
-- re-arm); at take-off the charge used is BotDriver.heldCharge (min(task charge, the fill or the T-253 drain)).
function BotDriver.chargeStale(chargeFrom: number?, task: Task?, _chargeTime: number): boolean
	if chargeFrom == nil then
		return false
	end
	return task == nil or task.jumpAt == nil
end

-- T-253 part B slice 3: how often the player's jump rules bite a driven bot (report counters, never read by the
-- driver): a take-off moved later by Jump.Lockout, a release on the drain (held past full + FullHold), a hold drained
-- to empty (cancelled: no take-off). Callers reset them (BotDriver.resetJumpRuleCounts).
BotDriver.jumpRuleCounts = { lockoutDelays = 0, drained = 0, cancelled = 0 }
function BotDriver.resetJumpRuleCounts()
	BotDriver.jumpRuleCounts = { lockoutDelays = 0, drained = 0, cancelled = 0 }
end

-- T-253 part B slice 3: the take-off time of a jump planned at `jumpAt` under Jump.Lockout from the bot's last take-off
-- at `lastT0` (a bot releases Space at its take-off, so that is its lockout clock; nil = none): no earlier than
-- lastT0 + Lockout. A bot never holds a press it can't use, so the plan's take-off waits instead.
function BotDriver.lockoutJumpAt(jumpAt: number, lastT0: number?): number
	if lastT0 == nil then
		return jumpAt
	end
	return math.max(jumpAt, lastT0 + Tune.get("Jump.Lockout"))
end

-- T-253 part B slice 3: the charge a take-off uses after holding `held` s toward the task's `charge`: the fill
-- (held / ChargeTime) up to full, then the drain (JumpMath.chargeAt: a bot holding past full + FullHold releases on
-- the drain), capped at `charge`. Returns (charge, drained, cancelled): cancelled = held to empty (no take-off).
function BotDriver.heldCharge(charge: number, held: number, chargeTime: number): (number, boolean, boolean)
	if held < chargeTime then
		return math.min(charge, held / chargeTime + 1e-9), false, false
	end
	if held <= chargeTime + Config.Jump.FullHold + 1e-9 then
		return math.min(charge, 1), false, false
	end
	local c, cancelled = JumpMath.chargeAt(held, chargeTime, Config.Jump.FullHold, Tune.get("Jump.DrainTime"))
	return math.min(charge, c), true, cancelled
end

-- The ground frame [gPrev, g]. R-066 step 3: the frame is cut at every planned instant inside it (run-up start,
-- standing-charge start, take-off, dive), so each action starts at its planned instant, not at the first frame end
-- at / after it: the move before it runs at the old velocity, a take-off flies the rest of the frame on its arc from the
-- take-off point, a dive lunges the rest of the frame from where it started.
local function stepGround(b: Body, a: Adapter, gPrev: number, g: number)
	local dt = g - gPrev
	local task = if b.passive then nil else b.task
	local dv = b.debugVel
	if dv and g >= dv.untilT then
		b.debugVel = nil
		dv = nil
	end
	local useDv = dv ~= nil
	local plan = if useDv then nil else task -- the task that steers the move (a debug velocity overrides it)
	if plan then
		faceTask(b, plan, g)
	elseif task == nil then
		unturn(b)
	end
	local chargeTime = Tune.get("Jump.ChargeTime")
	if BotDriver.chargeStale(b.chargeFrom, task, chargeTime) then
		b.chargeFrom = nil
	end
	local lastAir = b.lastAir
	if task and task.jumpAt and lastAir then
		local at = BotDriver.lockoutJumpAt(task.jumpAt, lastAir.t0) -- T-253 part B slice 3: Jump.Lockout
		if at > task.jumpAt then
			task.jumpAt = at
			BotDriver.jumpRuleCounts.lockoutDelays += 1
		end
	end
	local jumpAt, diveAt = nil :: number?, nil :: number?
	if task then
		jumpAt = BotDriver.instant(task.jumpAt, gPrev, g)
		diveAt = BotDriver.instant(task.diveAt, gPrev, g)
	end
	-- the ground part of this frame ends at a take-off, else at a dive (a take-off wins, as before: no dive in the
	-- air), else at the frame end
	local stop = jumpAt or diveAt or g
	local t = gPrev
	local sprinting = false
	while true do
		-- the jump charge starts at its instant (before: at the first frame end at / after it), so a standing charge
		-- stops the body from then on
		-- A-151: a commit block's charge starts at its chargeAt (held to the take-off)
		local cs = if task and task.jumpAt
			then task.chargeAt or task.jumpAt - (task.jumpCharge or 0) * chargeTime
			else nil
		if cs and b.chargeFrom == nil and cs <= t then
			b.chargeFrom = math.max(cs, gPrev)
		end
		if t >= stop then
			break
		end
		local cut = stop
		if cs and b.chargeFrom == nil and cs < cut then
			cut = cs
		end
		local runFrom = if plan and plan.running then plan.runFrom else nil
		if runFrom and runFrom > t and runFrom < cut then
			cut = runFrom
		end
		sprinting = groundPiece(b, a, plan, useDv, t, cut) > Tune.get("Movement.WalkSpeed") + 1e-6
			or sprinting
		t = cut
	end
	if plan then
		b.stance = BotBrain.motion.stanceAt(plan, g, b.pos, a.staminaValue()) -- R-063 fix 2: late stance entry; T-247: stance sprints
	end
	a.stamina(dt, g, sprinting)
	a.grounded(t)
	local dj = b.debugJump
	if dj and g >= dj.at then
		b.debugJump = nil
		BotDriver.takeOff(b, a, g, dj.charge, dj.running, dj.block, false)
	end
	if not task or b.air then
		return
	end
	local used, drained, cancelled = 0, false, false
	if jumpAt then
		used, drained, cancelled =
			BotDriver.heldCharge(task.jumpCharge or 0, jumpAt - (b.chargeFrom or jumpAt), chargeTime)
		if drained then
			BotDriver.jumpRuleCounts.drained += 1
		end
		if cancelled then
			-- T-253 part B slice 3: held to empty: no take-off and no stamina; the hold ends and the take-off (still due)
			-- starts a fresh press
			BotDriver.jumpRuleCounts.cancelled += 1
			b.chargeFrom = nil
			jumpAt = nil
		end
	end
	if jumpAt then
		task.jumpAt = nil
		-- R-131 fix 2 (b): a standing attack is braked at its take-off. planAttack's standing plan meets the ball and
		-- lands at the take-off point (no carry), and its body is driven there "due at goalAt" = chargeFrom; with a
		-- charge of 0 that is the take-off itself, so it could arrive at full speed and turn into a running jump by
		-- speed. A charged one is already stopped from chargeFrom (standingCharge). T-137: a jump set is a standing jump too.
		if (task.kind == "attack" or task.kind == "set") and not task.running then
			b.vel = Vector3.zero
		end
		local air = BotDriver.takeOff(
			b,
			a,
			jumpAt,
			used,
			task.running == true,
			task.kind == "block",
			task.kind == "attack" or task.kind == "jumpserve",
			task.airRelease,
			task.kind == "jumpserve"
		)
		-- T-104 part 2: the plan's glide choice at take-off (its read crossing; no new read, so no delay)
		local cross, crossAt = task.blockCross, task.crossAt
		if air.block and cross and crossAt and Tune.get("Bot.BlockGlide") >= 0.5 then
			local side = BotDriver.glideSide(air, b.facing, jumpAt, cross, crossAt, 1)
			if side then
				BotDriver.steerAir(air, jumpAt, side, b.facing)
			end
		end
		stepAir(b, a, air, g) -- the rest of the frame on the arc
	elseif diveAt then
		task.diveAt = nil
		if a.diveAllowed(diveAt) then
			local dir = task.diveDir or b.facing
			local start = Vector3.new(b.pos.X, BotBrain.diveY(), b.pos.Z) -- R-153: the map's lunge rides the lowered root
			b.dive = { at = diveAt, dir = dir, start = start, used = false }
			b.facing = dir
			a.dove(diveAt, task.kind == "predive")
			local p = DiveMath.predictedRoot(start, dir, g - diveAt) -- the rest of the frame on the lunge
			b.pos = lungeRoot(b, p)
			b.vel = Vector3.zero
		else
			groundPiece(b, a, plan, useDv, diveAt, g) -- no stamina for it: the rest of the frame on the ground
		end
	end
	if task.kind == "serve" and task.tossAt and g >= task.tossAt then
		a.toss(task, g)
	end
end

-- Standing on its goal with nothing scheduled: the full ground step would only face the task, stop and regen.
-- R-157: a root off the standing height (any path that leaves one) takes the full step, which stands it up.
function BotDriver.atRest(b: Body): boolean
	if b.air or b.dive or b.press or b.chargeFrom or b.debugVel or b.debugJump then
		return false
	end
	if math.abs(b.pos.Y - STAND) > 1e-6 then
		return false
	end
	local task = b.task
	if task == nil or b.passive then
		return true
	end
	return task.kind == "base"
		and task.jumpAt == nil
		and task.diveAt == nil
		and task.pressAt == nil
		and math.abs(task.goal.X - b.pos.X) + math.abs(task.goal.Z - b.pos.Z) < 1e-4
end

-- One frame [gPrev, g] of body `b` (see the header). Nothing happens on a zero / negative frame.
function BotDriver.stepBody(b: Body, a: Adapter, gPrev: number, g: number)
	b.prevPos = b.pos
	local dt = g - gPrev
	if dt <= 0 then
		return
	end
	if BotDriver.atRest(b) then -- the same result as the full step, cheaper (the sim steps many idle bodies)
		local task = b.task
		if task and not b.passive then
			faceTask(b, task, g)
		else
			unturn(b)
		end
		b.vel = Vector3.zero
		b.stance = false
		a.stamina(dt, g, false)
		a.finish(g)
		return
	end
	local air = b.air
	local dive = b.dive
	if air then
		stepAir(b, a, air, g)
		airFacing(b, g)
		a.stamina(dt, g, false)
	elseif dive then
		local p = DiveMath.predictedRoot(dive.start, dive.dir, g - dive.at)
		b.pos = lungeRoot(b, p)
		if not DiveMath.busy(g, dive.at) then
			-- R-157: the body stands up the instant the dive ends (a player's HipHeight is restored then), not on the next
			-- full ground step: a rally-over / passive body takes the atRest path and would stay at the lowered root
			b.dive = nil
			b.pos = Vector3.new(b.pos.X, STAND, b.pos.Z)
		end
		b.vel = Vector3.zero
		a.stamina(dt, g, false)
	else
		stepGround(b, a, gPrev, g)
	end
	local task = b.task
	local pressAt = if task and not b.passive then BotDriver.instant(task.pressAt, gPrev, g) else nil
	if task and pressAt then
		-- R-066 step 3: the press starts (and its buffer runs) from its planned instant inside the frame; a touch sweep
		-- clamps its entry to `from` (an entry earlier in the frame = the ball already in the box when the press began)
		local kind = task.pressKind :: string
		task.pressAt = nil
		if a.pressAllowed(task, kind, pressAt) then
			b.press = { kind = kind, from = pressAt, untilT = pressAt + BotDriver.bufferOf(kind) }
			a.pressed(kind, pressAt)
		end
	end
	local press = b.press
	if press and g > press.untilT then
		b.press = nil
		a.pressExpired(press.kind)
	end
	a.finish(g)
end

-- Step 2: the aim commit (A-054). Per body, built once by its driver (the hooks close over the body).
export type AimAdapter = {
	ball: () -> (Trajectory.Trajectory?, number), -- the live ball and its version; nil = no commits now (no ball, a pick)
	lead: () -> number, -- the commit lead (s) for this body; <= 0 = never commits
	level: () -> number, -- the difficulty it aims at
	frameDt: () -> number, -- one frame of the driver (the press fires on the first frame at / after the contact)
	power: (tc: number) -> number, -- the power multiplier it would hit with at tc (stamina / Zone)
	seen: (now: number, t: number) -> { StillpointMath.Defender }, -- the opponents seen at `now`, projected to t
	opponents: (level: number) -> { BotTeam.Defender }, -- the opponents as attackAim's reach model
	blockCheck: () -> boolean, -- false = aim without the block check (MatchSim's aimIgnoresBlock rows)
	rng: () -> BotBrain.Rng, -- the driver's aim stream (read per commit: the game re-seeds it per session)
	-- after task.aimCommit is set; `covered` (A-085, recording only) = the commit's own block check (nil = none)
	committed: (
		commit: BotBrain.AimCommit,
		params: { [string]: any },
		covered: ((Trajectory.Trajectory, number, Vector3) -> boolean)?
	) -> (),
}

-- A-054: if `b`'s attack is due at game time g, commit its aim now: the predicted contact on the live ball at the
-- planned contact, the charge its jump gives there, its power now, and attackAim's draw with the block check
-- against what it sees. The hitter's own contact instant isn't exact (the press fires on the first frame at /
-- after it, the ball enters the hand box somewhere in that frame), so a cell is open only if the paths from every
-- contact of that window are (BotBrain.commitContactTimes / pathsCovered; A-050). Returns whether it committed.
function BotDriver.commitAim(b: Body, a: AimAdapter, g: number): boolean
	local task = b.task
	if b.passive or not task then
		return false
	end
	local traj, version = a.ball()
	if not traj or not BotBrain.aimCommitDue(task, g, a.lead()) then
		return false
	end
	-- T-236 part B: a called attack's aim waits for the set it was planned on (a Quick's contact can come sooner after
	-- the set than the lead: before the touch the live ball is still the pass, whose contact point means nothing).
	-- R-230: "the call still holds" has one definition (BotBrain.callHolds, the real-set replan's test too). Exits:
	-- the set within Bot.CallKeep (commits that frame), the replan's new task (no callBall), contactAt reached.
	if task.callBall and (task.contactAt :: number) > g and not BotBrain.callHolds(task, traj, g) then
		return false
	end
	local tc = math.max(task.contactAt :: number, g)
	local contact = Trajectory.positionAt(traj, tc)
	local from = b.spikeFrom or task.jumpAt or tc
	local speedPower = a.power(tc)
		* TouchMath.spikeSpeed(TouchMath.spikeCharge(tc - from))
		/ Tune.get("Spike.MaxSpeed")
	local covered: ((Trajectory.Trajectory, number, Vector3) -> boolean)? = nil
	if a.blockCheck() then
		local prepared = StillpointMath.prepare(a.seen(g, tc))
		local others: { BotBrain.CommitContact } = {}
		for _, t in BotBrain.commitContactTimes(traj, tc, a.frameDt(), g) do
			table.insert(others, {
				p = Trajectory.positionAt(traj, t),
				t = t,
				prepared = StillpointMath.prepare(a.seen(g, t)),
			})
		end
		covered = function(path: Trajectory.Trajectory, flight: number, cell: Vector3): boolean
			return BotBrain.pathsCovered(path, flight, cell, others, speedPower, b.side, prepared)
		end
	end
	local level = a.level()
	local aim, cell, margin, yaw = BotBrain.attackAim(
		a.rng(),
		level,
		contact,
		speedPower,
		b.side,
		TouchMath.flatUnit(task.facing) or b.facing,
		a.opponents(level),
		covered
	)
	local commit: BotBrain.AimCommit =
		{ at = g, version = version, traj = traj, cell = cell, aim = aim, yaw = yaw, margin = margin }
	task.aimCommit = commit
	a.committed(commit, {
		tc = tc,
		cell = cell,
		margin = margin,
		lead = (task.contactAt :: number) - g,
		speedPower = speedPower,
	}, covered)
	return true
end

-- T-108 part 3a (A-073): a driver's per-team wrapper; nil = run the body as is (the game).
export type Scope = (team: string, fn: () -> ()) -> ()

local function inScope<R>(scope: Scope?, team: string, body: () -> R): R
	if not scope then
		return body()
	end
	local out: R
	scope(team, function()
		out = body()
	end)
	return out
end

-- Step 3: the defence commit (T-090 spec 2). One per driver (the hooks close over the driver's state).
export type CheckAdapter = {
	-- the live ball: a key that changes on every new trajectory (ball version / trajectory identity), its touch kind
	-- and toucher; nil = no commits now (no ball, a Stillpoint pick, not 6v6)
	ball: () -> (any?, string?, number?),
	possession: () -> string?, -- the attacking team (rally possession)
	attackerAirborne: (attacking: string, toucher: number?) -> boolean, -- anyone of `attacking` but the toucher in the air
	team: (team: string) -> { [number]: Body }, -- the driver's bodies on `team` by id
	delay: (team: string) -> number, -- BotBrain.commitDelay at `team`'s level
	world: (team: string) -> BotBrain.World, -- the planner's world now (the live ball)
	read: (team: string, hitter: BotBrain.BotView, odds: { BotTeam.LaneOdd }?) -> (), -- after the hitter is read
	assigned: (id: number, task: Task) -> (), -- after a body took its commit task
	scope: Scope?, -- T-108 part 3a: the defending team's part runs inside it (nil = as is)
}

-- The defence commit's memory: which ball it is waiting on, from when, and whether it already committed.
-- T-097 part 2 slice 2c (A-100): `intent` = the driver's per-team intent memos (BotBrain.newIntent), shared with its
-- PlanState and handed to the world (World.intent); nil = none.
-- T-148: `seen` = when the take-off was first seen on this ball (the take-off read's jump timing).
export type CommitState = {
	key: any?,
	at: number,
	done: boolean,
	intent: { [string]: BotBrain.IntentMemo }?,
	seen: number?,
}

function BotDriver.newCommitState(intent: { [string]: BotBrain.IntentMemo }?): CommitState
	return { key = nil, at = 0, done = false, intent = intent, seen = nil }
end

-- T-148 step 2 (Bot.ThreatRead): the block re-planned on the hitter seen in the air (BotBrain.takeoffRead from its
-- first-seen time `seen`). Each grounded, non-passive body of `mine` holding a block task is re-timed to peak at the
-- read crossing (BotBrain.retimeBlock; the main blocker's glide target moves to the read crossing).
-- A-147: a blocker counts only if its box can be on the read crossing by the crossing time: a grounded one by
-- BotBrain.crossSlack (lateral gap - glide reach <= the box's half span), one in the air on a block by its glide choice
-- (BotDriver.glideSide: the best margin of square / left / right, the ball's radius counted). When nobody covers the
-- crossing, the block is (re)assigned on the read (BotBrain.takeoffBlock) to bodies that are not in the air or diving;
-- a re-timed blocker the new block doesn't take keeps its re-time only if it can still join it (slack >= -Block.Width:
-- its box next to a box on the crossing), else it goes back to a base task where it stands (commitDefence then gives it
-- a defence task). No new block found = the re-times stand. Returns how many bodies changed.
BotDriver._retimeOnlyForTests = false -- A-147 mutation: the pre-A-147 rule (any block task counts, wherever it is)

function BotDriver.takeoffBlock(
	w: BotBrain.World,
	team: string,
	hitter: BotBrain.BotView,
	seen: number,
	mine: { [number]: Body },
	g: number,
	assigned: (id: number, task: Task) -> ()
): number
	local pa = BotBrain.takeoffRead(w, team, hitter, seen)
	if not pa or #pa.window == 0 then
		return 0
	end
	local bp = BotBrain.blockPlanWindow(pa.window, BotBrain.sideSign(team))
	if not bp then
		return 0
	end
	local legacy = BotDriver._retimeOnlyForTests
	local views: { [number]: BotBrain.BotView } = {}
	for _, v in w.bots do
		views[v.id] = v
	end
	local radius = Config.Ball.Diameter / 2
	local covered, changed = false, 0
	local short: { [number]: number } = {} -- re-timed (or untouched) grounded blockers that don't cover: their slack
	local crossHeld, bestId, bestSlack = false, nil :: number?, -math.huge
	for id, b in mine do
		local task = b.task
		local air = b.air
		if air and air.block then
			if legacy then
				covered = true
			else
				local side, m0, mL, mR = BotDriver.glideSide(air, b.facing, g, bp.cross, bp.crossAt, 1)
				if side ~= nil and math.max(m0, mL, mR) >= -radius then
					covered = true
				end
			end
		elseif task and task.kind == "block" and not b.passive and not b.dive then
			local jumpAt, charge, noTop = BotBrain.retimeBlock(task, bp, g, b.chargeFrom)
			if noTop and not b.chargeFrom then
				-- A-171 (a) (Bot.BlockWipeAware): no timing tops the read: the block is dropped (a base task where it
				-- stands, as A-147's dropped blocker; commitDefence then gives it a defence task). A charging body keeps
				-- its block (its charge can't be undone).
				local base: Task = { kind = "base", goal = b.pos, goalAt = g, facing = task.facing }
				b.task = base
				assigned(id, base)
				changed += 1
				continue
			end
			if jumpAt and charge then
				task.jumpAt, task.jumpCharge = jumpAt, charge
				task.goalAt = math.min(task.goalAt, jumpAt - charge * Tune.get("Jump.ChargeTime"))
				if task.blockCross then
					task.blockCross, task.crossAt = bp.cross, bp.crossAt
				end
				assigned(id, task)
				changed += 1
			end
			crossHeld = crossHeld or task.blockCross ~= nil
			local v = views[id]
			if legacy then
				covered = true
			elseif v and task.jumpAt then
				local slack = BotBrain.crossSlack(w, v, task.goal, task.goalAt, task.jumpAt :: number, bp)
				if slack > bestSlack then
					bestId, bestSlack = id, slack
				end
				if slack >= 0 then
					covered = true
				else
					short[id] = slack
				end
			end
		end
	end
	-- A-147: the slack assumes the glide to the read crossing, so a block with no glide target (a tap block planned
	-- with no read) gets it on its best-placed blocker
	if bestId and not crossHeld then
		local task = (mine[bestId] :: Body).task :: Task
		task.blockCross, task.crossAt = bp.cross, bp.crossAt
	end
	if covered then
		return changed
	end
	local taken = 0
	for id, task in BotBrain.takeoffBlock(w, team, pa) do
		local b = mine[id]
		if b and not b.passive and not (b.air or b.dive) then
			b.press = nil
			b.stance = false
			b.task = task
			assigned(id, task)
			changed += 1
			taken += 1
			short[id] = nil
		end
	end
	if taken == 0 then
		return changed
	end
	for id, slack in short do
		local b = mine[id]
		if slack < -Tune.get("Block.Width") and not b.chargeFrom then
			local task = b.task :: Task
			local base: Task = { kind = "base", goal = b.pos, goalAt = g, facing = task.facing }
			b.task = base
			assigned(id, base)
			changed += 1
		end
	end
	return changed
end

-- commitCheck's part for the defending `team` (inside its scope).
local function commitTeam(
	a: CheckAdapter,
	st: CommitState,
	g: number,
	key: any,
	team: string,
	attacking: string,
	toucher: number?
): boolean
	local mine = a.team(team)
	if next(mine) == nil or not a.attackerAirborne(attacking, toucher) then
		return false
	end
	if st.key == key then
		if st.done or g < st.at then
			return false
		end
	else
		local delay = a.delay(team)
		st.key, st.at, st.done, st.seen = key, g + delay, false, g
		if delay > 0 then
			return false
		end
	end
	local w = a.world(team)
	if st.intent then
		w.intent = st.intent
		if Tune.get("Bot.IntentBoard") >= 0.5 then
			-- R-144: commitDefence's board path reads each body's current task (an unpicked intent run goes back to base)
			local prev: { [number]: BotBrain.Task } = {}
			for id, b in mine do
				if b.task then
					prev[id] = b.task
				end
			end
			w.prev = prev
		end
	end
	local hitter = BotBrain.attackTakeoff(w, team)
	if not hitter then
		return false
	end
	st.done = true
	if BotBrain.threatOn() then
		BotDriver.takeoffBlock(w, team, hitter, st.seen or g, mine, g, a.assigned)
	end
	local blocking: { [number]: BotTeam.BlockView } = {}
	for id, b in mine do
		local task = b.task
		if task and task.kind == "block" then
			-- R-090: task.goal is the blocker's root (blockRoot); the view carries its box centre.
			blocking[id] = BotBrain.blockView(
				task.goal,
				BotBrain.sideSign(team),
				BotBrain.blockTop(task.jumpCharge or 1)
			)
		end
	end
	local tasks, odds = BotBrain.commitDefence(w, team, hitter, blocking)
	a.read(team, hitter, odds)
	for id, task in tasks do
		local b = mine[id]
		if b and not b.passive and not (b.air or b.dive or b.chargeFrom) then
			b.press = nil
			b.stance = false
			b.task = task
			a.assigned(id, task)
		end
	end
	return true
end

-- T-090 spec 2: when an attacker (not the setter) takes off under a live set, the defending team's bodies commit once
-- per set, BotBrain.commitDelay after the take-off was first seen: the hitter read from visible state
-- (BotBrain.attackTakeoff), then commitDefence around our own block. A body in the air, diving, charging a jump or
-- passive keeps its task. Returns whether it committed.
function BotDriver.commitCheck(a: CheckAdapter, st: CommitState, g: number): boolean
	local key, kind, toucher = a.ball()
	local attacking = a.possession()
	if key == nil or not BotBrain.threatKind(kind) or attacking == nil then -- T-148: + apes with Bot.ThreatRead
		return false
	end
	local team = if attacking == "A" then "B" else "A"
	return inScope(a.scope, team, function(): boolean
		return commitTeam(a, st, g, key, team, attacking, toucher)
	end)
end

-- Step 4: the replan (one per driver; the hooks close over the driver's state).
export type PlanAdapter = {
	-- the live ball: a key that changes on every new trajectory, its touch kind and toucher; nil = no plan now (no
	-- ball, a Stillpoint pick in flight)
	ball: () -> (any?, string?, number?),
	begin: (kind: string?, toucher: number?) -> (), -- a new ball, before any team plans (the game: sends, the toss)
	teams: () -> { string }, -- the teams in planning order
	team: (team: string) -> { [number]: Body }, -- the driver's bodies on `team` by id
	world: (team: string) -> BotBrain.World, -- the planner's world now at `team`'s level (`prev` is set by the driver)
	level: (team: string) -> number, -- `team`'s difficulty (BotBrain.keepTask)
	ready: (id: number) -> boolean, -- may body `id` try Stillpoint now (assign's callback)
	planned: (team: string, w: BotBrain.World, tasks: { [number]: Task }) -> (), -- after assign, before any apply
	stillpoint: (id: number, task: Task) -> (), -- an attack task a body is about to take: set task.stillpoint
	kept: (id: number) -> (), -- a pre-dive due inside the reaction stays
	fate: (id: number, fate: string, old: Task?, new: Task) -> (), -- T-099: a commit-time pre-dive at a spike's replan
	assigned: (id: number, task: Task) -> (), -- after a body took its new task
	scope: Scope?, -- T-108 part 3a: each team's plan (world .. assigned) runs inside it (nil = as is)
}

-- The replan's memory: the ball key the current tasks were planned for.
export type PlanState = { key: any?, intent: { [string]: BotBrain.IntentMemo }? } -- intent: as CommitState's

function BotDriver.newPlanState(intent: { [string]: BotBrain.IntentMemo }?): PlanState
	return { key = nil, intent = intent }
end

-- replan's part for one `team` with a body (inside its scope).
local function planTeam(
	a: PlanAdapter,
	g: number,
	team: string,
	mine: { [number]: Body },
	bodies: { [string]: { [number]: Body } },
	teams: { string },
	kind: string?,
	toucher: number?,
	intent: { [string]: BotBrain.IntentMemo }?
)
	local tossing = kind == "Toss" or kind == "JumpToss"
	local spike = kind == "Spike" or kind == "Feint"
	local w = a.world(team)
	if intent then
		w.intent = intent
	end
	-- R-070: each body's task before this plan (a live intercept that still covers the new path is sticky).
	local prev: { [number]: Task } = {}
	for _, t in teams do
		for id, b in bodies[t] do
			if b.task then
				prev[id] = b.task
			end
		end
	end
	w.prev = prev
	local tasks = BotBrain.assign(w, team, a.ready)
	a.planned(team, w, tasks)
	local lvl = a.level(team)
	for id, task in tasks do
		local b = mine[id] -- nil for a human (A-047: the brain may leave it the ball; never applied)
		if not b or b.passive then
			continue
		end
		local serving = tossing and toucher == id
		local busy = b.air ~= nil or b.dive ~= nil or b.chargeFrom ~= nil
		-- T-090: a pre-dive due inside the reaction stays.
		local keep = BotBrain.keepTask(b.task, g, lvl)
		if keep then
			a.kept(id)
		end
		-- T-099: a commit-time pre-dive at the spike's replan: kept / retimed / replaced.
		local fate = if spike and not busy then BotBrain.preDiveFate(b.task, task, keep) else nil
		if fate then
			a.fate(id, fate, b.task, task)
		end
		-- R-147 item 2: a charging body keeps its jump task unless the new task also takes off (the held charge
		-- carries to that take-off; BotDriver.chargeStale); a charge, once started, ends in a take-off.
		local charging = b.chargeFrom ~= nil and task.jumpAt == nil
		if not serving and not keep and not (busy and (task.kind == "base" or charging)) then
			if task.kind == "attack" then
				a.stillpoint(id, task)
			end
			if not busy then
				b.press = nil
				b.stance = false
			end
			b.task = task
			a.assigned(id, task)
		end
	end
end

-- On a new ball (key), every team with a body plans on it (BotBrain.assign, in adapter.teams order). Each body the
-- plan names takes its task unless: it is passive; it is the server of this toss (the serve follow-up is the
-- driver's); its pre-dive is due inside the reaction (BotBrain.keepTask); it is busy (in the air, diving,
-- charging) and the plan is only a base; or it is charging a jump and the plan has no take-off (R-147 item 2). A body that takes a task while not busy drops its press and stance.
-- Returns whether it planned.
function BotDriver.replan(a: PlanAdapter, st: PlanState, g: number): boolean
	local key, kind, toucher = a.ball()
	if key == nil or st.key == key then
		return false
	end
	st.key = key
	a.begin(kind, toucher)
	local bodies: { [string]: { [number]: Body } } = {}
	local teams = a.teams()
	for _, team in teams do
		bodies[team] = a.team(team)
	end
	for _, team in teams do
		local mine = bodies[team]
		if next(mine) == nil then
			continue
		end
		local scope = a.scope
		if scope then
			scope(team, function()
				planTeam(a, g, team, mine, bodies, teams, kind, toucher, st.intent)
			end)
		else
			planTeam(a, g, team, mine, bodies, teams, kind, toucher, st.intent)
		end
	end
	return true
end

-- T-136 part 2: `team` plans again on the ball its tasks were planned for (a set call made after the pass: the caller's
-- team re-plans with the call in its world). The same planTeam as replan (same apply rules), no `begin`, the other
-- teams untouched. Nothing happens when the live ball isn't the planned one (replan plans the new ball, call
-- included) or the team has no body. Returns whether it planned.
function BotDriver.replanTeam(a: PlanAdapter, st: PlanState, g: number, team: string): boolean
	local key, kind, toucher = a.ball()
	if key == nil or st.key ~= key then
		return false
	end
	local bodies: { [string]: { [number]: Body } } = {}
	local teams = a.teams()
	for _, t in teams do
		bodies[t] = a.team(t)
	end
	local mine = bodies[team]
	if mine == nil or next(mine) == nil then
		return false
	end
	local scope = a.scope
	if scope then
		scope(team, function()
			planTeam(a, g, team, mine, bodies, teams, kind, toucher, st.intent)
		end)
	else
		planTeam(a, g, team, mine, bodies, teams, kind, toucher, st.intent)
	end
	return true
end

-- Step 6: the block re-aim (T-090 part 9, A-056). One per driver (the hooks close over the driver's state).
export type ReaimAdapter = {
	-- the live ball: a key that changes on every new trajectory, its touch kind; nil = no re-aim now (no ball, a pick)
	ball: () -> (any?, string?),
	possession: () -> string?, -- the attacking team (rally possession)
	team: (team: string) -> { [number]: Body }, -- the driver's bodies on `team` by id
	world: (team: string) -> BotBrain.World, -- the planner's world now (the live ball)
	level: (team: string) -> number, -- `team`'s difficulty
	reaimed: (id: number, fromZ: number, toZ: number) -> (), -- after a blocker's goal moved
	glided: ((id: number, side: number) -> ())?, -- T-104 part 2: after a blocker in the air changed its glide side
	scope: Scope?, -- T-108 part 3a: the defending team's re-aim (from its Tune reads on) runs inside it (nil = as is)
}

-- The re-aim's memory: the ball it reads, the next read time, when each opponent was first seen in the air on it, and
-- each blocker's re-reads still on their way to its feet ({ at, z }, in order).
-- T-104 part 2: `airNextAt` / `airQueue` = the same for the blockers already in the air (the glide's re-reads: the
-- read crossing and its time).
export type ReaimState = {
	key: any?,
	nextAt: number,
	seen: { [number]: number },
	queue: { [number]: { { at: number, z: number } } },
	airNextAt: number,
	airQueue: { [number]: { { at: number, cross: Vector3, crossAt: number } } },
}

function BotDriver.newReaimState(): ReaimState
	return { key = nil, nextAt = 0, seen = {}, queue = {}, airNextAt = 0, airQueue = {} }
end

-- T-104 part 2: the in-air read's error along the net (studs) for body `id` at game time `g`, uniform in
-- +- Bot.GlideNoise x (2 - d): a fixed hash of (id, g), so a run is repeatable and the sim and the game draw alike.
function BotDriver.glideNoise(id: number, g: number, d: number): number
	local x = math.sin(id * 12.9898 + g * 78.233) * 43758.5453
	local u = x - math.floor(x)
	return (2 * u - 1) * BotLimits.get("GlideNoise") * (2 - math.clamp(d, 0, 1))
end

-- The bodies of `mine` that can still move their block spot: a live block task with its take-off still to come, on
-- the ground, not charging, not diving, not passive. Sorted by id (determinism).
type Blocker = { id: number, b: Body }

local function reaimable(mine: { [number]: Body }): { Blocker }
	local out: { Blocker } = {}
	for id, b in mine do
		local t = b.task
		if
			t
			and t.kind == "block"
			and t.jumpAt ~= nil
			and not b.passive
			and b.air == nil
			and b.dive == nil
			and b.chargeFrom == nil
		then
			table.insert(out, { id = id, b = b })
		end
	end
	table.sort(out, function(x, y)
		return x.id < y.id
	end)
	return out
end

-- T-104 part 2: the bodies of `mine` gliding a block: in the air on a block arc, not passive. Sorted by id.
local function gliders(mine: { [number]: Body }): { Blocker }
	local out: { Blocker } = {}
	for id, b in mine do
		local air = b.air
		if air and air.block and not b.passive then
			table.insert(out, { id = id, b = b })
		end
	end
	table.sort(out, function(x, y)
		return x.id < y.id
	end)
	return out
end

-- Which of `spots` (BotBrain.blockSpots) each blocker takes (Z by id): one blocker the spot nearest its goal; one
-- spot the blocker nearest it; two and two the pairing with the smaller largest move along the net (ties: in order).
local function pairSpots(blockers: { Blocker }, spots: { Vector3 }): { [number]: number }
	local function dz(k: Blocker, s: Vector3): number
		return math.abs((k.b.task :: Task).goal.Z - s.Z)
	end
	local out: { [number]: number } = {}
	if #blockers == 1 then
		local b, best = blockers[1], spots[1]
		for i = 2, #spots do
			if dz(b, spots[i]) < dz(b, best) then
				best = spots[i]
			end
		end
		out[b.id] = best.Z
	elseif #spots == 1 then
		local best = blockers[1]
		for i = 2, #blockers do
			if dz(blockers[i], spots[1]) < dz(best, spots[1]) then
				best = blockers[i]
			end
		end
		out[best.id] = spots[1].Z
	else
		local a, c = blockers[1], blockers[2]
		if math.max(dz(a, spots[2]), dz(c, spots[1])) < math.max(dz(a, spots[1]), dz(c, spots[2])) then
			out[a.id], out[c.id] = spots[2].Z, spots[1].Z
		else
			out[a.id], out[c.id] = spots[1].Z, spots[2].Z
		end
	end
	return out
end

-- T-090 part 9 (A-056): while the attacking team's set is live, the defending team re-reads the attack every
-- BotBrain.reaimEvery(level) (BotBrain.blockReread, visible state only) and queues each re-read for its blockers;
-- a re-read reaches a blocker BotBrain.reaimDelay(level) after it was made. Then each blocker takes its latest
-- arrived re-read: its goal moves along the net (Z) toward it, only as far as Movement.SprintSpeed covers by its charge
-- start, and only if it moves at least Bot.BlockReaimMin. The take-off time, charge and the goal's X stay the plan's.
-- Returns how many goals moved.
-- When each opponent of `team` was first seen in the air on this ball (the re-read's speed of the hitter's jump).
local function markSeen(st: ReaimState, w: BotBrain.World, team: string, g: number)
	for _, o in w.bots do
		if o.team ~= team and o.airborne and st.seen[o.id] == nil then
			st.seen[o.id] = g
		end
	end
end

-- T-104 part 2: the in-air half of the re-read (Bot.BlockGlide): every Bot.GlideReadEvery (x the level slow-down of
-- BotBrain.reaimEvery) the team re-reads the visible attack (BotBrain.blockReread) and queues its crossing, +- the
-- read error (glideNoise), for each blocker in the air; it reaches the blocker BotBrain.reaimDelay(level) later. Each
-- blocker then makes its glide choice (glideSide) on its latest arrived read, except that it stays square while a
-- mate's box in the air already covers that crossing (a double block keeps its two spots). Returns how many blockers
-- changed their side.
local function airReaim(a: ReaimAdapter, st: ReaimState, g: number, team: string): number
	local list = gliders(a.team(team))
	if #list == 0 then
		return 0
	end
	local lvl = a.level(team)
	if g >= st.airNextAt then
		st.airNextAt = g
			+ Tune.get("Bot.GlideReadEvery")
				* (1 + (1 - math.clamp(lvl, 0, 1)) * Config.Bot.BlockReaimSlow)
		local w = a.world(team)
		markSeen(st, w, team, g)
		local bp = BotBrain.blockReread(w, team, function(id: number): number
			return st.seen[id] or g
		end)
		if bp then
			local at = g + BotBrain.reaimDelay(lvl)
			for _, k in list do
				local c = bp.cross
				local q = st.airQueue[k.id]
				if not q then
					q = {}
					st.airQueue[k.id] = q
				end
				local z = c.Z + BotDriver.glideNoise(k.id, g, lvl)
				table.insert(q, { at = at, cross = Vector3.new(c.X, c.Y, z), crossAt = bp.crossAt })
			end
		end
	end
	local changed = 0
	for _, k in list do
		local q = st.airQueue[k.id]
		local read: { at: number, cross: Vector3, crossAt: number }? = nil
		while q and #q > 0 and q[1].at <= g do
			read = q[1]
			table.remove(q, 1)
		end
		if read then
			local covered = false
			for _, m in list do
				local ma = m.b.air
				if m.id ~= k.id and ma then
					local tau = read.crossAt - ma.t0
					if tau >= 0 and tau < ma.landAt then
						local root = BotDriver.airRoot(ma, tau)
						if
							BotDriver.boxMargin(root, m.b.facing, BotDriver.airLean(ma, tau), read.cross, 1)
							>= 0
						then
							covered = true
						end
					end
				end
			end
			local air = k.b.air :: Air
			local side = if covered
				then 0
				else (BotDriver.glideSide(air, k.b.facing, g, read.cross, read.crossAt, 1))
			if side and BotDriver.steerAir(air, g, side, k.b.facing) then
				changed += 1
				local hook = a.glided
				if hook then
					hook(k.id, side)
				end
			end
		end
	end
	return changed
end

-- blockReaim's part for the defending `team` (inside its scope).
local function reaimTeam(a: ReaimAdapter, st: ReaimState, g: number, key: any, team: string): number
	local ground = Tune.get("Bot.BlockReaimEvery") > 0
	local glide = Tune.get("Bot.BlockGlide") >= 0.5
	if not (ground or glide) then
		st.key = nil
		return 0
	end
	if st.key ~= key then
		st.key, st.seen, st.queue = key, {}, {}
		st.nextAt = -math.huge
		st.airQueue, st.airNextAt = {}, -math.huge
	end
	if glide then
		airReaim(a, st, g, team)
	end
	if not ground then
		return 0
	end
	local blockers = reaimable(a.team(team))
	if #blockers == 0 then
		return 0
	end
	local lvl = a.level(team)
	if g >= st.nextAt then
		st.nextAt = g + BotBrain.reaimEvery(lvl)
		local w = a.world(team)
		markSeen(st, w, team, g)
		local bp = BotBrain.blockReread(w, team, function(id: number): number
			return st.seen[id] or g
		end)
		if bp then
			local n = 0
			for _, o in w.bots do
				if o.team == team then
					n += 1
				end
			end
			local at = g + BotBrain.reaimDelay(lvl)
			-- T-111 part 1c: the spots are box centres; the goals are roots (BotBrain.blockRoot, Block.BoxSide).
			local side = BotBrain.sideSign(team)
			local roots: { Vector3 } = {}
			for _, sp in BotBrain.blockSpots(bp.spot, n == 6) do
				table.insert(roots, BotBrain.blockRoot(sp, side))
			end
			for id, z in pairSpots(blockers, roots) do
				local q = st.queue[id]
				if not q then
					q = {}
					st.queue[id] = q
				end
				table.insert(q, { at = at, z = z })
			end
		end
	end
	local moved = 0
	local hw = Court.halfWidth() - 1
	local chargeTime = Tune.get("Jump.ChargeTime")
	for _, k in blockers do
		local b = k.b
		local q = st.queue[k.id]
		local z: number? = nil
		while q and #q > 0 and q[1].at <= g do
			z = q[1].z
			table.remove(q, 1)
		end
		local task = b.task :: Task
		local left = (task.jumpAt :: number) - (task.jumpCharge or 0) * chargeTime - g
		if z and left > 0 then
			local reach = Tune.get("Movement.SprintSpeed") * left
			local to = math.clamp(math.clamp(z, b.pos.Z - reach, b.pos.Z + reach), -hw, hw)
			local from = task.goal.Z
			if math.abs(to - from) >= Config.Bot.BlockReaimMin then
				task.goal = Vector3.new(task.goal.X, task.goal.Y, to)
				a.reaimed(k.id, from, to)
				moved += 1
			end
		end
	end
	return moved
end

-- T-104 part 2: with Bot.BlockGlide on, the blockers in the air also re-read (airReaim) on any re-read interval; the
-- return value still counts only the goals moved on the ground.
function BotDriver.blockReaim(a: ReaimAdapter, st: ReaimState, g: number): number
	local key, kind = a.ball()
	local attacking = a.possession()
	if key == nil or not BotBrain.threatKind(kind) or attacking == nil then -- T-148: + apes with Bot.ThreatRead
		st.key = nil
		return 0
	end
	local team = if attacking == "A" then "B" else "A"
	return inScope(a.scope, team, function(): number
		return reaimTeam(a, st, g, key, team)
	end)
end

-- Step 7: the reflex press (R-069 fix 2, Bot.Reflex 1). One per driver (the hooks close over the driver's state).
export type ReflexRally = {
	possession: string?,
	touches: number,
	lastToucher: number?,
	lastWasBlock: boolean,
	servingTeam: string?,
	serveLive: boolean,
}

export type ReflexAdapter = {
	-- the live ball: its trajectory, touch kind and planned landing time; nil = no ball in play
	ball: () -> (Trajectory.Trajectory?, string?, number?),
	rally: () -> ReflexRally, -- the rally's touch state now (Rules.RallyState)
	teams: () -> { string },
	team: (team: string) -> { [number]: Body }, -- the driver's bodies on `team` by id
	teamSize: (team: string) -> number,
	oneVsOne: () -> boolean,
	level: (team: string) -> number, -- `team`'s difficulty (its reaction)
	mult: (id: number, g: number) -> number, -- the body's Zone hitbox multiplier at g
	step: () -> number, -- the path step the entry is searched with (the driver's frame)
	-- the game: a claim the bodies don't show (a human of `team` holding the bump stance near `at`, the ball point this
	-- bot would play: its box entry, R-210); nil = none
	claimed: ((team: string, at: Vector3, g: number) -> boolean)?,
	reflexed: (id: number, task: Task, entry: number) -> (), -- after the body took its reflex task
	scope: Scope?, -- T-108 part 3a: each team's reflex (its Tune reads on) runs inside it (nil = as is)
	-- A-202 (Bot.Reflex 2, the runtime trigger): the dive body `id` of `team` would start now (g) toward the live ball:
	-- the R-063 dive search from where it stands (BotBrain.backupDive with the decision at g), and the ball point it
	-- plays (for the human-claim test). nil hook = no runtime trigger (mode 2's plan-time half only).
	rescueDive: ((team: string, id: number, g: number) -> (Task?, Vector3?))?,
	rescued: ((id: number, task: Task, ownerId: number) -> ())?, -- after the body took its runtime dive
}

-- A body that may take a reflex: on the ground, not passive, not diving / charging / pressing, and its task neither
-- claims a ball nor has an action still due (a take-off, a dive, a press, a serve), and it didn't leave this ball to a
-- human (R-210: b.yieldedBall is the live trajectory).
local function reflexFree(b: Body, traj: Trajectory.Trajectory): boolean
	if b.passive or b.air or b.dive or b.chargeFrom or b.press or b.yieldedBall == traj then
		return false
	end
	local t = b.task
	if t == nil then
		return true
	end
	return not BotBrain.reflexClaims(t)
		and t.kind ~= "serve"
		and t.jumpAt == nil
		and t.diveAt == nil
		and t.pressAt == nil
end

local function reflexTeam(a: ReflexAdapter, g: number, team: string): boolean
	if not BotBrain.reflexOn() then
		return false
	end
	local traj, kind, landAt = a.ball()
	if traj == nil then
		return false
	end
	local mine = a.team(team)
	local ids: { number } = {}
	for id, b in mine do
		-- a teammate's posted claim: a ball task, a live press or a dive
		if b.press or b.dive or BotBrain.reflexClaims(b.task) then
			return false
		end
		table.insert(ids, id)
	end
	-- the team reacts to the new ball before it moves for it (the planner's reaction)
	if g < traj.t0 + BotBrain.reaction(a.level(team)) then
		return false
	end
	table.sort(ids)
	local rally = a.rally()
	local size, one = a.teamSize(team), a.oneVsOne()
	local untilT = math.min(g + Tune.get("Bot.ReflexHorizon"), landAt or math.huge)
	local claimed = a.claimed
	local bestId: number?, bestT: number, bestP: Vector3?, bestNo: number = nil, math.huge, nil, 0
	for _, id in ids do
		local b = mine[id]
		if not reflexFree(b, traj) then
			continue
		end
		local no = BotBrain.reflexTouchNo(rally, team, id, kind, one)
		if no == nil then
			continue
		end
		local t, p = BotBrain.reflexEntry(traj, b.pos, b.facing, g, untilT, a.step(), a.mult(id, g))
		-- R-210: the human's claim is tested at the ball point this bot would play, not where the bot stands
		if t and p and t < bestT and not (claimed and claimed(team, p, g)) then
			bestId, bestT, bestP, bestNo = id, t, p, no
		end
	end
	if bestId == nil or bestP == nil then
		return false
	end
	local b = mine[bestId]
	local task =
		BotBrain.reflexTask(b.pos, b.facing, g, bestT, bestP, BotBrain.reflexTarget(b.side, bestNo, size))
	b.stance = false
	b.task = task
	a.reflexed(bestId, task, bestT)
	return true
end

-- A-202 (Bot.Reflex 2): the runtime trigger. Per adapter and team, the watch on the live ball's bot owner: the body
-- whose receive / free / dive task (BotDriver.ownerContact) plays this ball, and its planned contact time. Kept after
-- the task's pressAt / diveAt is spent (the driver clears them when the action starts). `done` = this ball's trigger
-- has run (one per team per ball).
export type RescueWatch = { traj: Trajectory.Trajectory, id: number, contact: number, done: boolean }
local rescueWatches: { [ReflexAdapter]: { [string]: RescueWatch? } } =
	setmetatable({} :: any, { __mode = "k" })

-- The owner's planned contact on the live ball (`t0` = its start): a receive / free task's press (pending, or the live
-- press's start), a dive task's start + Dive.Duration (the last instant its box can meet the ball; pending or under
-- way). nil = the body holds no owner task with a contact still known, or the contact is before the ball was sent (a
-- stale plan: the owner's own touch made this ball).
function BotDriver.ownerContact(b: Body, t0: number): number?
	local task = b.task
	if task == nil or b.passive then
		return nil
	end
	local c: number? = nil
	if task.kind == "receive" or task.kind == "free" then
		c = task.pressAt or (if b.press then b.press.from else nil)
	elseif task.kind == "dive" then
		local at = task.diveAt or (if b.dive then b.dive.at else nil)
		c = if at then at + Tune.get("Dive.Duration") else nil
	end
	if c == nil or c <= t0 then
		return nil
	end
	return c
end

-- A-202's trigger instant: the owner's contact + 2 x VirtualLatency + one frame (`frame`, the driver's frameDt): the
-- earliest its touch could be visible to a teammate.
function BotDriver.rescueAt(contact: number, frame: number): number
	return contact + 2 * BotLimits.get("VirtualLatency") + frame
end

-- A body that may take the runtime dive: on the ground, not passive / diving / charging / pressing, not the ball it
-- left to a human (R-210), and either free (reflexFree) or the team's backup with nothing still due.
local function rescueFree(b: Body, traj: Trajectory.Trajectory): boolean
	if reflexFree(b, traj) then
		return true
	end
	if b.passive or b.air or b.dive or b.chargeFrom or b.press or b.yieldedBall == traj then
		return false
	end
	local t = b.task
	return t ~= nil and t.kind == "backup" and t.jumpAt == nil and t.diveAt == nil and t.pressAt == nil
end

-- Whether a teammate other than the owner is already the team's play on this ball: a planned backup dive or press
-- still due (A-202 addendum: the planned diver IS the team's mode-2 diver), a live press, or a dive started on it.
local function teamPlays(mine: { [number]: Body }, ids: { number }, ownerId: number, t0: number): boolean
	for _, id in ids do
		local b = mine[id]
		if id ~= ownerId then
			local t = b.task
			if b.press or (b.dive and b.dive.at > t0) then
				return true
			end
			if t and t.kind == "backup" and (t.diveAt ~= nil or t.pressAt ~= nil) then
				return true
			end
		end
	end
	return false
end

local function rescueTeam(a: ReflexAdapter, g: number, team: string): boolean
	local dive = a.rescueDive
	if dive == nil or BotBrain.reflexMode() < 2 then
		return false
	end
	local traj, kind, landAt = a.ball()
	local watches = rescueWatches[a]
	if watches == nil then
		watches = {}
		rescueWatches[a] = watches
	end
	if traj == nil then
		watches[team] = nil
		return false
	end
	local w: RescueWatch? = watches[team]
	if w and w.traj ~= traj then
		w = nil -- a new ball (any touch, the owner's too): a new watch
	end
	local mine = a.team(team)
	local ids: { number } = {}
	for id in mine do
		table.insert(ids, id)
	end
	table.sort(ids)
	-- the owner now (the lowest id holding an owner task with a known contact on this ball)
	local ownerId: number?, contact: number? = nil, nil
	for _, id in ids do
		local c = BotDriver.ownerContact(mine[id], traj.t0)
		if c then
			ownerId, contact = id, c
			break
		end
	end
	if ownerId and contact then
		if w == nil or w.id ~= ownerId then
			w = { traj = traj, id = ownerId, contact = contact, done = false }
		else
			w.contact = contact
		end
	elseif w then
		-- the owner's task no longer plays the ball (a replan, or it left the ball to a human): nothing to cover
		local ob = mine[w.id]
		local k = if ob and ob.task then ob.task.kind else nil
		if k ~= "receive" and k ~= "free" and k ~= "dive" then
			w = nil
		end
	end
	watches[team] = w
	if w == nil or w.done or g < BotDriver.rescueAt(w.contact, a.step()) then
		return false
	end
	if landAt and g >= landAt then
		return false
	end
	w.done = true -- the trigger runs once per team per ball
	if teamPlays(mine, ids, w.id, traj.t0) then
		return false
	end
	local rally = a.rally()
	local one = a.oneVsOne()
	local ball = Trajectory.positionAt(traj, g)
	-- the backup first (by id), then the free bodies nearest the ball now (ties: the lower id)
	local backups: { number } = {}
	local free: { number } = {}
	local dist: { [number]: number } = {}
	for _, id in ids do
		local b = mine[id]
		if id ~= w.id and rescueFree(b, traj) then
			if b.task and b.task.kind == "backup" then
				table.insert(backups, id)
			else
				local d = Vector3.new(b.pos.X - ball.X, 0, b.pos.Z - ball.Z).Magnitude
				dist[id] = d
				table.insert(free, id)
			end
		end
	end
	table.sort(free, function(x, y)
		return dist[x] < dist[y] or (dist[x] == dist[y] and x < y)
	end)
	for _, id in free do
		table.insert(backups, id)
	end
	local claimed = a.claimed
	for _, id in backups do
		if BotBrain.reflexTouchNo(rally, team, id, kind, one) == nil then
			continue
		end
		local task, p = dive(team, id, g)
		-- R-210: a human's claim is tested at the ball point this bot would play
		if task and not (claimed and p and claimed(team, p, g)) then
			local b = mine[id]
			task.reflex = true
			b.stance = false
			b.task = task
			if a.rescued then
				a.rescued(id, task, w.id)
			end
			return true
		end
	end
	return false
end

-- Each frame, before the bodies step: on each team (in adapter.teams order, inside its scope) with no posted claim on
-- the live ball, the free body (reflexFree) whose receive box the ball enters first within Bot.ReflexHorizon (the
-- team's reaction after the ball was sent; a legal touch, BotBrain.reflexTouchNo; ties: the lower id) takes
-- BotBrain.reflexTask: it stops, takes the stance and presses at the entry. Its task is then the team's claim, so
-- one body per team per ball. Nothing at Bot.Reflex 0. Returns how many bodies took one.
-- Bot.Reflex 2 adds A-202's runtime trigger on each team after its reflex (rescueTeam): when the team's bot owner of the
-- live ball (BotDriver.ownerContact) has not touched it by BotDriver.rescueAt (a touch makes a new ball) and the ball
-- hasn't landed, the team's backup, else the free body nearest the ball, dives (adapter.rescueDive). Not when a
-- teammate already plays it (a planned backup dive / press, a live press, a dive on this ball). A human owner is never
-- covered (only bodies own; a human's ball leaves no bot owner task). Rescues are reported through adapter.rescued.
function BotDriver.reflex(a: ReflexAdapter, g: number): number
	local n = 0
	for _, team in a.teams() do
		if inScope(a.scope, team, function()
			return reflexTeam(a, g, team)
		end) then
			n += 1
		end
		inScope(a.scope, team, function()
			return rescueTeam(a, g, team)
		end)
	end
	return n
end

-- T-090 part 9 (A-056, class F): the game's frame span for the aim commit's contact window: the real step g - gPrev,
-- clamped to [1/240, 1/30] (a hitch can't stretch the window past two 60 Hz frames); `last` when the step is empty.
function BotDriver.frameDt(gPrev: number, g: number, last: number): number
	if g <= gPrev then
		return last
	end
	return math.clamp(g - gPrev, 1 / 240, 1 / 30)
end

return BotDriver
