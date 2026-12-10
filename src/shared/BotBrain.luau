--!strict
--!native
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

local AttackValue = require("./AttackValue")
local BallSim = require("./BallSim")
local BotLimits = require("./BotLimits")
local JumpSetTally = require("./JumpSetTally")
local Config = require("./Config")
local Court = require("./Court")
local DiveMath = require("./DiveMath")
local JumpMath = require("./JumpMath")
local Stamina = require("./Stamina")
local TouchMath = require("./TouchMath")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")
local BotTeam = require("./BotTeam")
local SetCall = require("./SetCall")
local StillpointMath = require("./StillpointMath")
local TeamIntent = require("./TeamIntent")
local Zone = require("./Zone")

local BotBrain = {}

BotBrain.G = 196.2 -- character gravity (Workspace.Gravity)
-- R-049: the float numbers are live-tuned (P menu), so read them at use time, never at load: bots, players and the
-- Stillpoint map then share one jump.
-- T-253 part B slice 3: the horizontal root speed at a bot jump's Space press: a running jump sprints into its press
-- (Movement.SprintSpeed), a standing one is still (0). The jump's height bonus and float follow from it.
function BotBrain.pressSpeed(running: boolean?): number
	return if running then Tune.get("Movement.SprintSpeed") else 0
end
-- T-253 part B slice 3: the running bonus (studs) of that press: pressSpeed / Jump.RunBonusDivisor (sprint 24.4 -> 1.627).
function BotBrain.speedBonus(running: boolean?): number
	return JumpMath.speedBonus(BotBrain.pressSpeed(running), Tune.get("Jump.RunBonusDivisor"))
end
-- T-241 / T-253 part B slice 3: a jump's float cut, interpolated by its speed bonus through T-241's knots
-- (JumpMath.floatForBonus: Jump.FloatGravityCut at bonus 0, Jump.RunFloatGravityCut at RunMaxHeight - MaxHeight), the
-- player's own rule; `running` nil / false = a standing jump (bonus 0: Jump.FloatGravityCut exactly). Every reader of a
-- jump's flight passes the jump's own kind. Was: Jump.RunFloatGravityCut for any running jump.
function BotBrain.cut(running: boolean?): number
	local _, c = JumpMath.floatForBonus(
		BotBrain.speedBonus(running),
		Tune.get("Jump.FloatTime"),
		BotBrain.G,
		Tune.get("Jump.FloatGravityCut"),
		Tune.get("Jump.RunFloatGravityCut"),
		Tune.get("Jump.RunMaxHeight") - Tune.get("Jump.MaxHeight")
	)
	return c
end
function BotBrain.window(running: boolean?): number
	return JumpMath.windowFromTime(Tune.get("Jump.FloatTime"), BotBrain.G, BotBrain.cut(running))
end
-- { g, w, c } for JumpMath / StillpointMath gravity params (the standing jump's), with the running jump's window /
-- cut as rw / rc (T-241: a defender whose payload says `run` uses them).
function BotBrain.gravityParams(): { g: number, w: number, c: number, rw: number, rc: number }
	return {
		g = BotBrain.G,
		w = BotBrain.window(),
		c = BotBrain.cut(),
		rw = BotBrain.window(true),
		rc = BotBrain.cut(true),
	}
end
function BotBrain.jumpHeights(): any
	return {
		MinHeight = Tune.get("Jump.MinHeight"),
		MaxHeight = Tune.get("Jump.MaxHeight"),
		RunMinHeight = Tune.get("Jump.RunMinHeight"),
		RunMaxHeight = Tune.get("Jump.RunMaxHeight"),
	}
end
-- T-253 part B slice 3: the Jump keys JumpMath.heightFor reads (the client's jumpKeys, the same live-tuned reads).
function BotBrain.jumpKeys(): JumpMath.Jump253
	return {
		MinHeight = Tune.get("Jump.MinHeight"),
		MaxHeight = Tune.get("Jump.MaxHeight"),
		RunMaxHeight = Tune.get("Jump.RunMaxHeight"),
		MeterBonus = Config.Jump.MeterBonus,
		FullZone = Config.Jump.FullZone,
		RunBonusDivisor = Tune.get("Jump.RunBonusDivisor"),
	}
end
-- T-253 part B slice 3: the charge bonus (studs, 0..6) of a jump released at `charge` (JumpMath.chargeBonus, full zone).
function BotBrain.chargeBonus(charge: number): number
	local j = BotBrain.jumpKeys()
	return JumpMath.chargeBonus(charge, j.MeterBonus, j.FullZone, j.MaxHeight - j.MinHeight)
end
-- T-253 part B slice 3: the stamina a jump of `charge` costs: Stamina.JumpBaseCost 9 + its charge bonus (a full jump
-- 15). Was JumpCost 8 + JumpChargeCost 4 x charge.
function BotBrain.jumpCost(charge: number): number
	return Config.Stamina.JumpBaseCost + BotBrain.chargeBonus(charge)
end
-- T-253 part B slice 3: the charge a bot's jump actually uses when the stamina paid only `bonusUsed` of its charge
-- bonus (Stamina.jumpSpend short: the bonus capped at JumpShortBonusCap): `charge` when the whole bonus was paid, else
-- the charge whose bonus is `bonusUsed` (below the full zone: bonusUsed / MeterBonus).
function BotBrain.chargeForBonus(charge: number, bonusUsed: number): number
	if bonusUsed >= BotBrain.chargeBonus(charge) - 1e-9 then
		return charge
	end
	return math.clamp(math.max(bonusUsed, 0) / Config.Jump.MeterBonus, 0, 1)
end
-- T-253 part B slice 3: the offline sim's jump payment (the server's rule, PlayerStateService's payJump):
-- Stamina.spendForJumpBonus of the charge's bonus on stamina state `s` at `g`, x `mult` (Zone). Returns the charge the
-- paid bonus flies (chargeForBonus). Was Stamina.spendForJump (8 + 4c, the charge cut to the affordable one).
function BotBrain.payJump(s: Stamina.State, charge: number, g: number, mult: number): number
	local _, used = Stamina.spendForJumpBonus(s, BotBrain.chargeBonus(charge), g, mult)
	return BotBrain.chargeForBonus(charge, used)
end
BotBrain.STANDING_Y = 3 -- T062 rig standing root height (tests/StillpointAccuracy)
BotBrain.RIG_HIP = 2 -- T062 rig standing Humanoid.HipHeight (STANDING_Y = floor 0 + hip 2 + root half-height 1)
-- R-153: a diving bot's root height, the same as a diving player's (DiveMath.diveRootY: HipHeight x
-- Anim.DiveHipHeightScale for the whole dive), so its dive box is the one a player's lunge has (2.2, not 3).
function BotBrain.diveY(): number
	return DiveMath.diveRootY(BotBrain.STANDING_Y, BotBrain.RIG_HIP)
end
BotBrain.RUNUP = 0.3 -- s of straight sprint before a running take-off

-- T-253 part B slice 5 (Bot.ChargeSlowRun): a running bot holds its jump charge the way a player does, so its move
-- speed is Movement.SprintSpeed x JumpMath.chargeSlow from the press (Jump.ChargeSlowPerFrame, frame-rate free). The
-- run-up is straight and starts at the sprint: it starts `runLead(charge)` = max(RUNUP, the charge's fill) before the
-- take-off, so the press (charge x Jump.ChargeTime before it) is always made at full sprint (the press speed bonus,
-- BotBrain.pressSpeed). Flag 0 = the old sprint through the charge (RUNUP of run-up, full speed at take-off).
function BotBrain.chargeSlowOn(): boolean
	return Tune.get("Bot.ChargeSlowRun") >= 0.5
end

-- T-253 part B slice 5: seconds of full-speed travel the slowed cap gives over a hold of `h` s: the integral of
-- (1 - perFrame)^(60 t) over [0, h] (closed form; = h with no slowdown).
function BotBrain.slowTravel(h: number): number
	if h <= 0 then
		return 0
	end
	local k = 1 - math.clamp(Tune.get("Jump.ChargeSlowPerFrame"), 0, 1)
	if k >= 1 then
		return h
	end
	if k <= 0 then
		return 0
	end
	local a = -60 * math.log(k)
	return (1 - math.exp(-a * h)) / a
end

-- T-253 part B slice 5: a running take-off's charge hold (s from the press to the take-off).
local function runHold(charge: number): number
	return math.max(charge, 0) * Tune.get("Jump.ChargeTime")
end

-- T-253 part B slice 5: s from the start of a running take-off's straight run-up to the take-off.
function BotBrain.runLead(charge: number): number
	if not BotBrain.chargeSlowOn() then
		return BotBrain.RUNUP
	end
	return math.max(BotBrain.RUNUP, runHold(charge))
end

-- T-253 part B slice 5: a running take-off's flat speed at the take-off (the slowed cap at the end of its hold).
function BotBrain.runTakeoffSpeed(charge: number): number
	local sprint = Tune.get("Movement.SprintSpeed")
	if not BotBrain.chargeSlowOn() then
		return sprint
	end
	return sprint * JumpMath.chargeSlow(runHold(charge), Tune.get("Jump.ChargeSlowPerFrame"))
end

-- T-253 part B slice 5: the ground a running take-off's run-up covers (runLead before the take-off: full sprint to the
-- press, then the slowed hold). Flag 0: sprint x RUNUP.
function BotBrain.runDist(charge: number): number
	local sprint = Tune.get("Movement.SprintSpeed")
	if not BotBrain.chargeSlowOn() then
		return sprint * BotBrain.RUNUP
	end
	local h = runHold(charge)
	return sprint * (BotBrain.runLead(charge) - h + BotBrain.slowTravel(h))
end
-- studs: an attack meets the ball at its jump's apex when the ball is within this of the apex hand (contactTau);
-- A-153(b): the take-off read's reach band above the seen hand (predictContact)
BotBrain.APEX_REACH = 1.2
BotBrain.STANCE_LEAD = 0.45 -- s before the receive contact the bot drops into the bump stance
BotBrain.BACKUP_STANCE = 0.15 -- T-090: s before its contact the backup helper drops into the stance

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

-- T-253 part B slice 3: the apex height is the player's (JumpMath.heightFor: MinHeight + the charge bonus with its full
-- zone + the press speed's bonus), so a running full jump is 14.627 at sprint 24.4 (was RunMaxHeight 14.8) and a
-- standing full one 13; lowered by the jump kind's float (launchHeight).
function BotBrain.launchVy(charge: number, running: boolean): number
	local h = JumpMath.launchHeight(
		JumpMath.heightFor(charge, BotBrain.pressSpeed(running), BotBrain.jumpKeys()),
		BotBrain.G,
		BotBrain.window(running),
		BotBrain.cut(running)
	)
	return math.sqrt(2 * BotBrain.G * math.max(h, 0))
end

-- T-241: `running` = the jump's kind (its float); nil = standing.
function BotBrain.rise(vy0: number, tau: number, running: boolean?): number
	return JumpMath.riseAfter(vy0, tau, BotBrain.G, BotBrain.window(running), BotBrain.cut(running))
end

-- A-153(b): the vertical speed of a root `tau` s after a take-off at `vy0` (the phases of rise).
function BotBrain.vyAfter(vy0: number, tau: number, running: boolean?): number
	return JumpMath.vyAfter(vy0, tau, BotBrain.G, BotBrain.window(running), BotBrain.cut(running))
end

function BotBrain.airTime(vy0: number, running: boolean?): number
	return JumpMath.timeToLand(0, vy0, BotBrain.G, BotBrain.window(running), BotBrain.cut(running))
end

-- Seconds from take-off to the apex (vy = 0): full gravity down to the window, the cut gravity inside it.
function BotBrain.apexTime(vy0: number, running: boolean?): number
	local g, w, c = BotBrain.G, BotBrain.window(running), BotBrain.cut(running)
	if vy0 <= w then
		return vy0 / (g * (1 - c))
	end
	return (vy0 - w) / g + w / (g * (1 - c))
end

-- R-176: the rising-branch time whose rise is `need` (bisection; rise is monotonic up to the apex; nil if above the
-- apex), for a jump whose apex time `ta` and apex rise `apexRise` (= BotBrain.rise(vy0, ta)) the
-- caller has, with the float window `w` and cut `c` read once (BotBrain.rise reads them from Tune on every call). The
-- same steps on the same numbers, so the same answer.
local function risingTimeWith(
	vy0: number,
	ta: number,
	apexRise: number,
	need: number,
	w: number,
	c: number
): number?
	if need > apexRise then
		return nil
	end
	local g = BotBrain.G
	local lo, hi = 0, ta
	for _ = 1, 30 do
		local m = (lo + hi) / 2
		if JumpMath.riseAfter(vy0, m, g, w, c) < need then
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

-- T-111 part 1c: a block box's Z half span for lane / seal tests (box half width + the ball's radius), through Tune
-- so an edited hitbox (Hitboxes group) moves the bots' plans with it.
function BotBrain.blockHalfSpan(): number
	return Tune.get("Block.Width") / 2 + Config.Ball.Diameter / 2
end

-- T-111 part 1c: block spots are box centres (the lane / seal / pair math works in box Z). The root stands at the spot
-- minus the box's side offset along the blocker's right (net facing x up, TouchMath.blockBox). Block.BoxSide 0 = the spot.
function BotBrain.blockRoot(spot: Vector3, side: number): Vector3
	local side0 = Tune.get("Block.BoxSide")
	if side0 == 0 then
		return spot
	end
	return spot - BotBrain.netFacing(side):Cross(Vector3.yAxis) * side0
end

-- R-090: the inverse of blockRoot: the box centre (horizontal; Y and X kept) of a blocker whose root is `root`, facing the
-- net from `side`. TouchMath.blockBox puts the box Block.BoxSide along the blocker's right; the lane / seal / span math
-- works in box Z, so every BotTeam.BlockView carries this, never the root. No lean: a view is made before the bot's
-- in-air lean choice (T-104 part 2), so the upright box is the one the plan knows.
function BotBrain.blockCentre(root: Vector3, side: number): Vector3
	local side0 = Tune.get("Block.BoxSide")
	if side0 == 0 then
		return root
	end
	return root + BotBrain.netFacing(side):Cross(Vector3.yAxis) * side0
end

-- R-090: a BotTeam.BlockView from a blocker's root (pos = its box centre, blockCentre) and box top.
function BotBrain.blockView(root: Vector3, side: number, top: number): BotTeam.BlockView
	return { pos = BotBrain.blockCentre(root, side), top = top }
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

-- R-104: the end of the receiving team's read. A tape graze doesn't stop the ball (BallSim.tapeDeflect carries it on
-- over the net, slowed), so with Bot.TapeRead on the read runs on along the arc as seen, to its landing (or its net /
-- antenna event), and a defender moves to the ball before the tape; the tape's new trajectory replans from the tape
-- time (a new ball key). Bot.TapeRead 0 = planEnd (the read stops at the tape, so nobody plans it until then).
function BotBrain.readEnd(plan: BallSim.Plan): number
	if plan.tapeTime == nil or Tune.get("Bot.TapeRead") < 0.5 then
		return BotBrain.planEnd(plan)
	end
	local t = plan.landTime
	for _, e in { plan.netTime, plan.faultTime } do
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
	setCharge: number?, -- T-096 part 3 set by tempo: the player's set charge (0..1) sent with the Set (nil = legacy set)
	tempo: string?, -- T-096 part 3 set by tempo: "Quick" | "Medium" | "High", "Max" = A-109's capped fall-back (recording)
	setTarget: Vector3?, -- T-096 part 3 set by tempo: the hitter's contact point the set passes at the tempo (recording)
	setFlight: number?, -- T-096 part 3 step 3: the planned flight time to setTarget (the tempo's, a "Max" set's, or a Quick's own, T-236 part B)
	stanceFrom: number?,
	jumpAt: number?,
	jumpCharge: number?,
	running: boolean?,
	runFrom: number?,
	airRelease: number?, -- T-104: s after take-off the move input is let go (JumpMath.carry); nil = held all flight
	diveAt: number?,
	diveDir: Vector3?,
	style: string?, -- serve: "floater" | "jump"
	tossAt: number?,
	stillpoint: boolean?, -- attack: try Stillpoint at the contact
	targetSide: number?, -- attack / free ball: the X sign of the court to hit into
	defence: string?, -- T-090: the read-defence role ("line" | "cross" | "deep" | "tip" | "mid" | "commit" | "predive")
	contactAt: number?, -- A-054 attack: the planned contact time (planAttack's tc, no press noise)
	gridOffset: number?, -- A-088 item 2 attack: the plan's tc-grid offset (s; Bot.AttackGridRandom only; recording)
	aimCommit: AimCommit?, -- A-054 attack: the aim the hitter committed to BotBrain.aimCommitLead before contactAt
	blockCross: Vector3?, -- T-104 part 2 block: the read's net crossing the box is for (the glide's target; nil = none)
	chargeAt: number?, -- A-151 block: the jump charge starts here and is held to jumpAt (nil = jumpAt - jumpCharge x ChargeTime)
	crossAt: number?, -- T-104 part 2 block: its time
	-- T-096 part 3 setter-call rule (Bot.SetByTempo): an attack planned at the call, before the Set touch, on the
	-- called set's planned path (BotBrain.calledPlan). `callBall` = the planned ball at contactAt; `callTakeoff` =
	-- the plan's take-off (the cover's point). The replan on the real set keeps the task while the real ball at
	-- contactAt is within Bot.CallKeep of callBall (BotBrain.callHolds).
	callBall: Vector3?,
	callTakeoff: Vector3?,
	-- T-136 part 2: a set task made on a player's call (BotBrain.callSet): the called / used tempo, the "Called X → Y"
	-- note, the planned contact the tracking re-aims from (BotBrain.trackCall). nil = no call.
	call: SetCall.Info?,
	-- T-137: a jump set (BotBrain.jumpSetTask): the Set task also takes off (jumpAt / jumpCharge, standing). nil = standing.
	jumpSet: boolean?,
	-- T-147: an attack on our own pass (touch 2, BotBrain.apeChoice). nil = not an ape.
	ape: boolean?,
	-- R-192 (Bot.PlannedHitter): a bot set task's planned hitter (the set plan's choice at the pass). The touch-3 plan
	-- on that set reads it from the setter's task (w.prev). nil = none / flag 0.
	setFor: number?,
	-- R-069 fix 2: a reflex receive (BotBrain.reflexTask; Bot.Reflex 1), for the logs. nil = a planned task.
	reflex: boolean?,
}

-- A-054: a hitter's committed aim: the target cell (nil = no open cell -> spikeAim's `aim`), the yaw error drawn with
-- it, the ball it was read on (MatchSim: the ball version; BotService: the live trajectory).
export type AimCommit = {
	at: number,
	version: number,
	traj: Trajectory.Trajectory?,
	cell: Vector3?,
	aim: Vector3,
	yaw: number,
	margin: number?,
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
	role: string, -- "setter" | "hitter" | "def"; 6v6 (T-083): "setter" | "outside" | "middle" | "opposite"
	slot: number,
	position: number?, -- T-083: court position 1..6 (rotation); nil = the slot
	human: boolean?, -- R-074: a human's view (BotService humanViewOf): its task is never applied
	zoneUntil: number?, -- R-148: the replicated Zone end (NetZoneUntil, game time); nil / 0 = no Zone
	vy: number?, -- A-153(b): the root's vertical speed (studs/s) while airborne (visible); nil = not given
	run: boolean?, -- T-241: that jump is a running jump (its own float, Jump.RunFloatGravityCut); nil = standing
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
	difficulty: number?, -- T-083: 0..1 (nil = Tune "Bot.Difficulty", Config.Bot.Difficulty)
	attackPhase: number?, -- T-090 part 7: our hitter's planAttack grid offset (s; MatchSim robustness row, nil = 0)
	prev: { [number]: Task }?, -- R-070: each bot's task before this plan (nil = none: no sticky intercepts)
	blockAudit: { [string]: any }?, -- T-090 part 9c: if given, assign writes the block search's audit here (sim log)
	setAudit: { [string]: any }?, -- A-085: if given, the 6v6 set choice writes its options here (sim log; recording only)
	-- R-165: if given, a bot setter's set plan is counted here (JumpSetTally: planned / in system / jump candidates /
	-- jump picked, the reasons a jump was turned down); recording only. MatchSim and BotService keep one each.
	jumpSetTally: JumpSetTally.Tally?,
	intentAudit: { [string]: any }?, -- T-097 part 2: if given, commitDefence writes the defence's coverage here (sim log)
	-- T-097 part 2 slice 2c (A-100) + A-107: each team's memo kept across plan points (BotBrain.newIntent, the driver's;
	-- nil = none). Read only with Bot.IntentBoard 1: it holds only R-144's base tasks; every call reads on a fresh board.
	intent: { [string]: IntentMemo }?,
	-- T-136 part 2: the planning team's active set call (the server's call state, part 1; only the caller's team gets
	-- it). nil = no call: every plan is the one without it.
	call: SetCall.Call?,
}

-- T-097 part 2 slice 2c + A-107 (T-171.2: Bot.IntentKeep's kept board deleted): one team's memo on the opponents' set
-- it is reading. It holds only R-144's base tasks; every read is from the defenders now on a fresh board.
export type IntentMemo = {
	key: { t0: number, p0: Vector3, v0: Vector3 }?, -- the set the base tasks are for (nil = none yet)
	-- R-144: each read member's planner task at the last plan point on this set (before the picks overwrote it), so a
	-- bot that loses its claim at the take-off commit goes back to it, not to its old intent spot.
	base: { [number]: Task }?,
}

-- R-063 + R-069 step 1: ONE movement model, used by the planner (feasibility: `travel` / `reaches`) and by the body
-- (BotDriver.moveToward's speed: `speed`; the bump stance: `stanceAt`), so a plan judged feasible is met on time.
--   * cruise: sprint while stamina > 1, else walk (the body's rule; a trip whose needed speed is <= 0.9 x walk walks,
--     and walk speed > that need, so it still arrives early);
--   * the reaction is a start delay the caller adds (`delay`): BotLimits.reaction() for attack plans, reactionOf(w) for
--     the team plan. The body itself does not wait it (Q-045);
--   * the stance (R-063 fix 2, option b): a receive task's stance starts at its stanceFrom only once the rest of the
--     trip fits at stance speed by goalAt (or at goalAt), so a bot still sprinting in drops into the stance at the
--     last moment it can still make its spot. Before, the stance always started at stanceFrom (contact - 0.45) and
--     capped a sprinting bot at 9.6 studs/s for the last 0.35 s: up to ~5 studs late on a plan called feasible.
BotBrain.motion = {}

-- The cruise speed (studs/s) of a trip started with `stamina`.
function BotBrain.motion.cruise(stamina: number): number
	return if stamina > 1 then Tune.get("Movement.SprintSpeed") else Tune.get("Movement.WalkSpeed")
end

-- The bump stance's top speed (studs/s) for a bot with `stamina`. T-247 (human 10:05 PM Dec 7: "receive doesnt affect
-- speed you can walk you can sprint"): the stance moves by the same walk / sprint rule as outside it; only its walking
-- speed is scaled by Movement.BumpStanceSpeedMultiplier (1 since T-247; was 0.6 and walk only). `stamina` nil = walk.
function BotBrain.motion.stanceSpeed(stamina: number?): number
	if stamina ~= nil and stamina > 1 then
		return Tune.get("Movement.SprintSpeed")
	end
	return Tune.get("Movement.WalkSpeed") * Config.Movement.BumpStanceSpeedMultiplier
end

-- Seconds of moving to cover flat distance `d` (no start delay).
function BotBrain.motion.travel(d: number, stamina: number): number
	return d / BotBrain.motion.cruise(stamina)
end

-- Whether a bot at `pos` makes `goal` by game time `at`, starting to move `delay` s after `now`.
function BotBrain.motion.reaches(
	pos: Vector3,
	goal: Vector3,
	stamina: number,
	delay: number,
	now: number,
	at: number
): boolean
	return delay + BotBrain.motion.travel(flatDist(pos, goal), stamina) <= at - now
end

-- The body's ground speed cap this step: `need` = the speed that arrives on time.
function BotBrain.motion.speed(need: number, stamina: number, stance: boolean): number
	local walk = Tune.get("Movement.WalkSpeed")
	if stamina > 1 and need > walk * 0.9 then
		return Tune.get("Movement.SprintSpeed") -- T-247: the stance sprints too
	end
	return if stance then walk * Config.Movement.BumpStanceSpeedMultiplier else walk
end

-- Whether a receive task holds the bump stance at game time `g` with the body at `pos` (and `stamina`, T-247: nil =
-- walk): from its stanceFrom on, once the rest of the trip to its goal fits at stance speed by goalAt (always from goalAt on). 1e-3 studs absorbs the
-- float32 Vector3 rounding of a trip stepped frame by frame (a walk exactly on time at 144 fps is ~1e-4 short).
function BotBrain.motion.stanceAt(task: Task, g: number, pos: Vector3, stamina: number?): boolean
	if task.pressKind ~= "Receive" or task.stanceFrom == nil or g < (task.stanceFrom :: number) then
		return false
	end
	local left = task.goalAt - g
	return left <= 0 or flatDist(pos, task.goal) <= BotBrain.motion.stanceSpeed(stamina) * left + 1e-3
end

local function speedOf(b: BotView): number
	return BotBrain.motion.cruise(b.stamina)
end

local function reach(b: BotView, goal: Vector3, now: number, at: number): boolean
	return BotBrain.motion.reaches(b.pos, goal, b.stamina, BotLimits.reaction(), now, at)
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
	if not t or t <= from + BotLimits.reaction() or t >= untilT then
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
	airRelease: number?, -- T-104: a running attack lets go of the move input at take-off (0); nil = held (jump serve)
	goal: Vector3,
	goalAt: number,
}

-- T-104: the court bound a hitter's root keeps from the net plane (studs; the take-off, the contact and the landing).
-- T-128: the net wall's body clear (Config.Court.NetWall.BodyClear, 0.6), the same bound the driver pins every bot root to.
BotBrain.NET_CLEAR = Court.netClear()

-- T-104: the stamina a running attack with `charge` needs at the plan: the run-up's sprint, the jump and the spike.
function BotBrain.runupStamina(charge: number): number
	local st = Config.Stamina
	return Tune.get("Stamina.SprintCostPerSecond") * BotBrain.runLead(charge) -- T-253 B slice 5: the whole run-up
		+ BotBrain.jumpCost(charge) -- T-253 part B slice 3: 9 + the charge bonus
		+ st.SpikeCost
end

-- T-104 (part 0's measured flight): a running hitter's flat carry from take-off to `tau` after it and over the whole
-- flight, running at sprint speed along `facing` and letting go of the input at take-off.
-- T-253 part B slice 5: `speed` = the take-off's flat speed (BotBrain.runTakeoffSpeed of its charge); nil = sprint.
function BotBrain.runCarry(facing: Vector3, tau: number, speed: number?): (Vector3, number)
	local v: number = speed or Tune.get("Movement.SprintSpeed")
	local delay, accel = Tune.get("Bot.AirInputDelay"), Tune.get("Bot.AirAccel")
	local off = JumpMath.carry(facing * v, tau, delay, accel)
	return off, JumpMath.carryTotal(v, delay, accel)
end

local CHARGES = { 0, 0.5, 1 }
BotBrain.ATTACK_STEP = 1 / 30 -- planAttack's contact-time grid (s)
-- R-077 cleanup: the court bounds planAttack and readContact share (one copy each used to be a literal).
BotBrain.ATTACK_SIDE_SLACK = 4 -- studs past the sideline a hitter's contact root may be
BotBrain.SCAN_TAIL = 0.02 -- s before `untilT` where the attack / read contact scans stop
-- T-129 / A-127: test-only switch (MatchLog.spec's R-070 contrast row). Never set by Config / Tune; read only at the
-- stickyIntercept call site in the owner auction.
BotBrain._noStickyForTests = false

-- planAttack's air time to a contact `need` studs above the take-off root for a jump of `vy0` (apex `ta`, `apexRise`):
-- the apex when it is within 1.2 studs of the need, else the rising branch's time (nil = the jump can't get there).
-- R-176: attackAt uses the air time only when it is >= `minTau`, so a contact the jump reaches before minTau returns nil
-- (attackAt rejects nil and a short tau alike). The bisection's answer stays within ta / 2^30 above the root (rise
-- increases on [0, ta]), so when the rise at minTau - 1e-6 already reaches `need` (or that time is past the apex) its
-- answer is below minTau: one rise instead of the 30 bisection steps.
local function risingContactTau(
	vy0: number,
	ta: number,
	apexRise: number,
	need: number,
	w: number,
	c: number,
	minTau: number
): number?
	if math.abs(apexRise - need) <= BotBrain.APEX_REACH then
		return ta
	end
	local early = minTau - 1e-6
	if early >= ta or (early > 0 and JumpMath.riseAfter(vy0, early, BotBrain.G, w, c) >= need) then
		return nil
	end
	return risingTimeWith(vy0, ta, apexRise, need, w, c)
end

-- T-234 / A-233 (Bot.DescentSpike): a full-charge contact after the apex, in the float, for a jump that lands `land` s
-- after take-off. From `from` = max(minTau, ta) the hand only falls: when it is still at or above `need` there, the
-- falling-branch time whose rise is `need` (bisection on [from, land]); when it is already below `need` but within
-- APEX_REACH of it, `from` itself (the ball just above the hand, the apex step's band). nil = the hand is more than
-- APEX_REACH below the ball by then, the jump lands first, or the ball is at / under the standing hand (need <= 0).
local function descentTau(
	vy0: number,
	ta: number,
	land: number,
	need: number,
	w: number,
	c: number,
	minTau: number
): number?
	local from = math.max(minTau, ta)
	if need <= 0 or from >= land then
		return nil
	end
	local g = BotBrain.G
	local hand = JumpMath.riseAfter(vy0, from, g, w, c)
	if hand < need then
		return if need - hand <= BotBrain.APEX_REACH then from else nil
	end
	local lo, hi = from, land
	for _ = 1, 30 do
		local m = (lo + hi) / 2
		if JumpMath.riseAfter(vy0, m, g, w, c) > need then
			lo = m
		else
			hi = m
		end
	end
	return lo
end

-- Mutation hook (tests only): descentTau never answers (the pre-T-234 contacts with Bot.DescentSpike 1).
BotBrain._noDescentForTests = false

-- planAttack's contact time: the rising branch / apex (risingContactTau); with `descent` (a full-charge scan with
-- Bot.DescentSpike, T-234) a contact that comes before `minTau` there is looked for after the apex (descentTau).
local function contactTau(
	vy0: number,
	ta: number,
	apexRise: number,
	need: number,
	w: number,
	c: number,
	minTau: number,
	land: number?
): number?
	local tau = risingContactTau(vy0, ta, apexRise, need, w, c, minTau)
	if land == nil or (tau and tau >= minTau) or BotBrain._noDescentForTests then
		return tau
	end
	return descentTau(vy0, ta, land, need, w, c, minTau)
end

-- T-234 / A-233: whether full-charge attack scans may meet the ball after the apex (Bot.DescentSpike).
function BotBrain.descentSpikeOn(): boolean
	return Tune.get("Bot.DescentSpike") >= 0.5
end

-- R-176: the numbers attackAt reads per charge that don't depend on the contact (launch speed, apex time and rise, the
-- float window / cut, the Tune reads), read once per scan instead of once per grid step and charge. Built from the
-- same calls, so attackAt's answers are unchanged.
-- T-234: `descent` = this scan may meet the ball after the apex (a full-charge scan with Bot.DescentSpike); each
-- jump's `land` (its air time) bounds that search.
-- T-253 part B slice 5: `runSpeed` / `runDist` / `runLead` = a running take-off's speed, run-up ground and run-up
-- time at this charge (BotBrain.runTakeoffSpeed / runDist / runLead; read once per scan like the rest).
type AttackJump = {
	charge: number,
	vy0: number,
	ta: number,
	apexRise: number,
	land: number,
	runSpeed: number,
	runDist: number,
	runLead: number,
}
type AttackCtx = {
	jumps: { AttackJump },
	w: number,
	c: number,
	sprint: number,
	chargeTime: number,
	descent: boolean,
}
local function attackCtx(running: boolean, descent: boolean?): AttackCtx
	local jumps: { AttackJump } = {}
	for i, charge in CHARGES do
		local vy0 = BotBrain.launchVy(charge, running)
		local ta = BotBrain.apexTime(vy0, running)
		jumps[i] = {
			charge = charge,
			vy0 = vy0,
			ta = ta,
			apexRise = BotBrain.rise(vy0, ta, running),
			land = BotBrain.airTime(vy0, running),
			runSpeed = BotBrain.runTakeoffSpeed(charge),
			runDist = BotBrain.runDist(charge),
			runLead = BotBrain.runLead(charge),
		}
	end
	return {
		jumps = jumps,
		w = BotBrain.window(running), -- T-241: the jump kind's float
		c = BotBrain.cut(running),
		sprint = Tune.get("Movement.SprintSpeed"),
		chargeTime = Tune.get("Jump.ChargeTime"),
		descent = descent == true,
	}
end

-- T-104 part 2 (A-072.3 / .4): with `fullSpike` (A-077 item 1's RunRetryFull retry) a running attack meets the ball
-- only once its spike has the full charge (Spike.ChargeTime after take-off); without it the running apex's rising
-- branch can meet the set ~0.23 s up, at ~0.58 charge. planAttack's shortest air time to the contact. (T-171.1: the
-- always-on Bot.RunFullSpike probe was KILLED and deleted.)
-- T-234 / A-233: with Bot.DescentSpike a standing full-charge scan exists too (the wait for the full charge).
local function attackMinTau(running: boolean, serve: boolean, fullSpike: boolean?): number
	local full = fullSpike and not serve and (running or BotBrain.descentSpikeOn())
	return if full then math.max(0.12, Tune.get("Spike.ChargeTime")) else 0.12
end

-- T-234: whether a scan meets the ball after the apex: a full-charge attack scan with Bot.DescentSpike.
local function scanDescent(serve: boolean, fullSpike: boolean?): boolean
	return fullSpike == true and not serve and BotBrain.descentSpikeOn()
end

-- planAttack's pick at one contact time `tc` with the ball at `ball`: the first charge (0, 0.5, 1) whose jump meets it
-- at least `minTau` after take-off from a legal spot the hitter can reach in time (R-093: the reader asks this too, so
-- its spike quality is the planner's own). nil = no charge works at this tc.
local function attackAt(
	b: BotView,
	ball: Vector3,
	tc: number,
	now: number,
	facing: Vector3,
	running: boolean,
	serve: boolean,
	margin: number?,
	minTau: number,
	ctx: AttackCtx
): AttackPlan?
	local s = Config.Spike
	local need = ball.Y - s.HandUp - BotBrain.STANDING_Y
	-- R-176: a ball above every charge's reach (contactTau is nil for each: not within 1.2 of the apex and above it)
	-- has no plan; return before the root vectors are built (contactTau's own comparisons, so the same steps pass)
	local reachable = false
	for _, jump in ctx.jumps do
		if math.abs(jump.apexRise - need) <= 1.2 or need <= jump.apexRise then
			reachable = true
			break
		end
	end
	if not reachable then
		return nil
	end
	local root = flat(ball) - facing * s.HandForward
	local rootOk = serve or (root.X * b.side >= BotBrain.NET_CLEAR and math.abs(root.X) <= Court.halfLength())
	if rootOk and math.abs(root.Z) <= Court.halfWidth() + BotBrain.ATTACK_SIDE_SLACK then
		for _, jump in ctx.jumps do
			local charge = jump.charge
			local tau = contactTau(
				jump.vy0,
				jump.ta,
				jump.apexRise,
				need,
				ctx.w,
				ctx.c,
				minTau,
				if ctx.descent then jump.land else nil
			)
			if tau and tau >= minTau then
				-- T-104: a running attack (not the jump serve) lets go of the input at take-off: the measured carry
				local release = running and not serve
				-- R-176: an attack (not a serve) is taken only when its charge starts after the reaction and a
				-- running one has the run-up stamina; both are plain numbers, so they are checked before the take-off
				-- vectors are built (the same plan is returned, fewer Vector3 operations on the steps that fail).
				local ready = now + BotLimits.reaction()
				if
					not serve
					and (
						(tc - tau) - charge * ctx.chargeTime < ready
						or (release and b.stamina < BotBrain.runupStamina(charge))
					)
				then
					continue
				end
				local takeoff, landing
				if release then
					local off, total = BotBrain.runCarry(facing, tau, jump.runSpeed) -- T-253 B slice 5: the slowed take-off
					takeoff = root - off
					landing = takeoff + facing * total
				else
					local hvel = if running then facing * jump.runSpeed else Vector3.zero
					takeoff = root - hvel * tau
					landing = takeoff
				end
				local jumpAt = tc - tau
				local okSpot = if serve
					then Court.behindBaseline(takeoff.X, if b.side < 0 then "A" else "B") and math.abs(
						takeoff.X
					) >= Court.halfLength() + (margin or 0.3)
					else takeoff.X * b.side >= BotBrain.NET_CLEAR
						-- T-104: never into the net plane before or after contact (the carry is monotone)
						and landing.X * b.side >= BotBrain.NET_CLEAR
						and (not release or b.stamina >= BotBrain.runupStamina(charge))
				local chargeFrom = jumpAt - charge * ctx.chargeTime
				if okSpot and serve and running then
					-- Jump serve: sprint straight from where the server stands to the take-off point.
					local ahead = flat(takeoff) - flat(b.pos)
					local d = ahead:Dot(facing)
					-- T-253 part B slice 5: the hold covers less ground (the slowed cap): full sprint to the press, then
					-- the hold's travel (flag 0: sprint all the way)
					local slow = BotBrain.chargeSlowOn()
					local hold = charge * ctx.chargeTime
					local held = if slow then ctx.sprint * BotBrain.slowTravel(hold) else 0
					local runFrom = if slow
						then jumpAt - hold - (d - held) / ctx.sprint
						else jumpAt - d / ctx.sprint
					local lateral = (ahead - facing * d).Magnitude
					if
						d >= 1
						and d >= held
						and lateral <= 0.5
						and runFrom >= now + BotLimits.reaction()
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
				elseif okSpot and chargeFrom >= ready then
					-- T-253 part B slice 5: the run-up (its ground and time) at this charge
					local goal = if running then takeoff - facing * jump.runDist else takeoff
					local goalAt = if running then jumpAt - jump.runLead else chargeFrom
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
							runFrom = if running then jumpAt - jump.runLead else nil,
							airRelease = if release then 0 else nil,
							goal = goal,
							goalAt = goalAt,
						}
					end
				end
			end
		end
	end
	return nil
end

-- R-176: the ball positions the attack scans sample, shared within one BotBrain.assign. Keyed by the trajectory
-- itself (a scan on another path, e.g. a called set's, is not shared) and the exact grid time; a trajectory is never
-- changed after Trajectory.new, so a stored position is the one positionAt would give.
local scanMemo: { traj: Trajectory.Trajectory, pos: { [number]: Vector3 } }? = nil
local function scanBall(traj: Trajectory.Trajectory, tc: number): Vector3
	local m = scanMemo
	if m and m.traj == traj then
		local seen: Vector3? = m.pos[tc]
		if seen then
			return seen
		end
		local p = Trajectory.positionAt(traj, tc)
		m.pos[tc] = p
		return p
	end
	return Trajectory.positionAt(traj, tc)
end

-- planAttack's scan (local, so BotBrain.attackKind's canonical grid is this code, not whatever BotBrain.planAttack is:
-- the R-075 guard shifts the hitter's planner through that entry, and the visible kind must not move with it).
local function scanAttack(
	b: BotView,
	traj: Trajectory.Trajectory,
	now: number,
	untilT: number,
	facing: Vector3,
	running: boolean,
	serve: boolean,
	margin: number?, -- serve: studs the take-off stays behind the baseline (default 0.3)
	phase: number?, -- T-090 part 7: offset of the tc grid (s, MatchSim's half-step robustness row; nil = 0)
	fullSpike: boolean? -- A-077 item 1: a running attack meets the ball only with a full spike charge
): AttackPlan?
	local step = BotBrain.ATTACK_STEP
	local tc = now + BotLimits.reaction() + 0.2 + (phase or 0)
	local minTau = attackMinTau(running, serve, fullSpike)
	local ctx = attackCtx(running, scanDescent(serve, fullSpike))
	while tc < untilT - BotBrain.SCAN_TAIL do
		local plan = attackAt(b, scanBall(traj, tc), tc, now, facing, running, serve, margin, minTau, ctx)
		if plan then
			return plan
		end
		tc += step
	end
	return nil
end

function BotBrain.planAttack(
	b: BotView,
	traj: Trajectory.Trajectory,
	now: number,
	untilT: number,
	facing: Vector3,
	running: boolean,
	serve: boolean,
	margin: number?, -- serve: studs the take-off stays behind the baseline (default 0.3)
	phase: number?, -- T-090 part 7: offset of the tc grid (s, MatchSim's half-step robustness row; nil = 0)
	fullSpike: boolean? -- A-077 item 1: a running attack meets the ball only with a full spike charge
): AttackPlan?
	return scanAttack(b, traj, now, untilT, facing, running, serve, margin, phase, fullSpike)
end

-- A-088 item 2: the planAttack tc-grid offset of one attack plan. With Bot.AttackGridRandom, one draw from `r` (the
-- plan stream) puts it uniformly in [0, ATTACK_STEP): `phase` (the sim's gridPhase robustness offset, nil = 0) plus
-- the draw, wrapped to one grid step, so every phase arm sees the same uniform offset. Without it: `phase`, no draw.
-- MatchSim and BotService both reach it through BotBrain.assign (one call site), so the game and the sim draw alike.
function BotBrain.attackGridOffset(r: Rng, phase: number?): number
	local p = phase or 0
	if Tune.get("Bot.AttackGridRandom") < 0.5 then
		return p
	end
	local step = BotBrain.ATTACK_STEP
	local o = (p + BotBrain.next(r) * step) % step
	return if o >= step then 0 else o
end

-- A-077 item 1: an attack plan's spike quality: the spike speed at its contact, with the charge held from take-off
-- (min(1, tau / Spike.ChargeTime), tau = tc - jumpAt), over Spike.MaxSpeed. 1 = a full spike.
function BotBrain.attackQuality(p: AttackPlan): number
	return TouchMath.spikeSpeed(TouchMath.spikeCharge(p.tc - p.jumpAt)) / Tune.get("Spike.MaxSpeed")
end

-- A-077 item 1: whether a running plan beats the standing one. It wins only when its spike quality is at most
-- Bot.RunSpeedTie below the standing one's AND its contact is at most Bot.RunTie (studs) lower; otherwise standing wins.
function BotBrain.runBeatsStand(traj: Trajectory.Trajectory, run: AttackPlan, stand: AttackPlan): boolean
	local yRun = Trajectory.positionAt(traj, run.tc).Y
	local yStand = Trajectory.positionAt(traj, stand.tc).Y
	return BotBrain.runBeatsStandQ(BotBrain.attackQuality(run), BotBrain.attackQuality(stand), yRun, yStand)
end

-- R-093: runBeatsStand's gate on its numbers (spike qualities and contact heights), shared by the hitter's choice and
-- the reader (BotBrain.readContact), so the two can't disagree on the rule.
function BotBrain.runBeatsStandQ(qRun: number, qStand: number, yRun: number, yStand: number): boolean
	return qRun >= qStand - Tune.get("Bot.RunSpeedTie") and yRun >= yStand - Tune.get("Bot.RunTie")
end

-- R-093: the spike quality (BotBrain.attackQuality) of planAttack's plan for hitter `b` meeting the ball at `ball` at
-- `tc` (seen at `now`), standing or `running`: the same per-contact pick (attackAt: charge, take-off spot, reach,
-- run-up stamina) the planner makes there. nil = the planner has no plan at that contact.
function BotBrain.planQuality(
	b: BotView,
	ball: Vector3,
	tc: number,
	now: number,
	facing: Vector3,
	running: boolean
): number?
	local plan = attackAt(
		b,
		ball,
		tc,
		now,
		facing,
		running,
		false,
		nil,
		attackMinTau(running, false, nil),
		attackCtx(running)
	)
	return if plan then BotBrain.attackQuality(plan) else nil
end

-- T-104 part 1: a hitter's attack plan: the standing one and (Bot.RunAttack) the running one. A human hitter runs in
-- whenever there's room, time and stamina, so the running one wins ties, but (A-077 item 1) only when it is not a
-- weaker spike (runBeatsStand). With Bot.RunRetryFull, a running plan that loses that way is searched once more with a
-- full spike charge (the later contact on the same set), which can still win. Returns the plan and whether it is the
-- full-charge retry.
-- `scan` = the scan it plans with (BotBrain.planAttack for the hitter's own grid, scanAttack for the canonical one).
type Scan = (
	BotView,
	Trajectory.Trajectory,
	number,
	number,
	Vector3,
	boolean,
	boolean,
	number?,
	number?,
	boolean?
) -> AttackPlan?
-- T-234 / A-233 (Bot.DescentSpike): a chosen plan that is not a full spike waits for the full charge (the same kind's
-- full-charge scan, which may meet the ball after the apex) when that contact is at most Bot.RunTie lower: the
-- runBeatsStand height gate. Returns (the plan, whether it is a full-charge plan). Flag 0: the plan as chosen.
local function waitForFull(
	scan: Scan,
	b: BotView,
	traj: Trajectory.Trajectory,
	now: number,
	untilT: number,
	facing: Vector3,
	phase: number?,
	pick: AttackPlan?
): (AttackPlan?, boolean)
	if pick == nil or not BotBrain.descentSpikeOn() or BotBrain.attackQuality(pick) >= 1 then
		return pick, false
	end
	local full = scan(b, traj, now, untilT, facing, pick.running, false, nil, phase, true)
	if
		full
		and Trajectory.positionAt(traj, full.tc).Y
			>= Trajectory.positionAt(traj, pick.tc).Y - Tune.get("Bot.RunTie")
	then
		return full, true
	end
	return pick, false
end

local function chooseAttack(
	scan: Scan,
	b: BotView,
	traj: Trajectory.Trajectory,
	now: number,
	untilT: number,
	facing: Vector3,
	phase: number?
): (AttackPlan?, boolean)
	local stand = scan(b, traj, now, untilT, facing, false, false, nil, phase)
	if Tune.get("Bot.RunAttack") < 0.5 then
		return waitForFull(scan, b, traj, now, untilT, facing, phase, stand)
	end
	local run = scan(b, traj, now, untilT, facing, true, false, nil, phase)
	if run == nil then
		return waitForFull(scan, b, traj, now, untilT, facing, phase, stand)
	elseif stand == nil then
		return waitForFull(scan, b, traj, now, untilT, facing, phase, run)
	end
	if BotBrain.runBeatsStand(traj, run, stand) then
		return waitForFull(scan, b, traj, now, untilT, facing, phase, run)
	end
	if Tune.get("Bot.RunRetryFull") >= 0.5 and BotBrain.attackQuality(run) < 1 then
		local full = scan(b, traj, now, untilT, facing, true, false, nil, phase, true)
		if full and BotBrain.runBeatsStand(traj, full, stand) then
			return full, true
		end
	end
	return waitForFull(scan, b, traj, now, untilT, facing, phase, stand)
end

-- R-109: the hitter's run / stand choice as the defence can see it: chooseAttack on the canonical tc grid (offset 0)
-- from the hitter's visible view (position, stamina, airborne) and the set. Nothing hidden goes in (no plan-grid offset,
-- no drawn charge), so the hitter (planAttackChoice) and the reader (readContact) get the same answer from the same
-- inputs. Returns ("run" | "stand" | nil = no plan on the canonical grid, the full-charge retry flag, that plan).
function BotBrain.attackKind(
	b: BotView,
	traj: Trajectory.Trajectory,
	now: number,
	untilT: number,
	facing: Vector3
): (string?, boolean, AttackPlan?)
	local plan, full = chooseAttack(scanAttack, b, traj, now, untilT, facing, nil)
	if plan == nil then
		return nil, false, nil
	end
	return if plan.running then "run" else "stand", full, plan
end

-- The hitter's attack plan at its own tc-grid offset `phase`. R-109 (Bot.RunKindVisible 1): the kind comes from
-- BotBrain.attackKind (the canonical grid), and only the contact time within that kind follows the offset, so a hidden
-- offset never flips run / stand (it did in 52 of 150 hand-made sets). A kind with no plan at this offset is planned on
-- the canonical grid from the offset's own step (R-184 item 1); still none (or no plan on the canonical grid) falls back
-- to the choice at the offset.
-- RunKindVisible 0 = the choice at the offset (as before).
function BotBrain.planAttackChoice(
	b: BotView,
	traj: Trajectory.Trajectory,
	now: number,
	untilT: number,
	facing: Vector3,
	phase: number?
): AttackPlan?
	if Tune.get("Bot.RunKindVisible") < 0.5 or Tune.get("Bot.RunAttack") < 0.5 then
		return (chooseAttack(BotBrain.planAttack, b, traj, now, untilT, facing, phase))
	end
	local kind, full = BotBrain.attackKind(b, traj, now, untilT, facing)
	if kind ~= nil then
		local plan = BotBrain.planAttack(
			b,
			traj,
			now,
			untilT,
			facing,
			kind == "run",
			false,
			nil,
			phase,
			if full then true else nil
		)
		if plan then
			return plan
		end
		-- R-184 item 1: the kind's contacts can fit between two grid points at this offset (a full-spike run meets the
		-- set only in a window narrower than ATTACK_STEP), so the offset grid steps over them while the canonical grid
		-- hits one. Re-choosing at the offset then flipped run -> stand (22 / 4000 at TimeScale 1). The hitter keeps the
		-- kind the defence sees and plans it on the canonical grid from this offset's own step: phase floored to a whole
		-- step, so a hidden offset in [0, ATTACK_STEP) gets the canonical plan, and a caller whose phase is a start time
		-- (apeChoice's window) never gets a contact before the step its window opens on.
		local step = BotBrain.ATTACK_STEP
		local onGrid = math.floor((phase or 0) / step + 1e-6) * step
		if onGrid ~= (phase or 0) then
			plan = BotBrain.planAttack(
				b,
				traj,
				now,
				untilT,
				facing,
				kind == "run",
				false,
				nil,
				onGrid,
				if full then true else nil
			)
			if plan then
				return plan
			end
		end
	end
	return (chooseAttack(BotBrain.planAttack, b, traj, now, untilT, facing, phase))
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

local function difficulty(w: World): number
	return math.clamp(w.difficulty or Tune.get("Bot.Difficulty"), 0, 1)
end

-- Seconds a bot needs before it can move for a new ball (the base reaction + the difficulty's added delay).
function BotBrain.reaction(d: number): number
	return BotLimits.reaction() + (1 - d) * Config.Bot.ExtraReaction
end

local function reactionOf(w: World): number
	return BotBrain.reaction(difficulty(w))
end

-- Arrival (s from now) at `goal`, and whether the sprint there empties the bot's stamina (+ Bot.EmptySprintPenalty).
local function arrival(w: World, b: BotView, goal: Vector3): number
	local d = flatDist(b.pos, goal)
	local t = reactionOf(w) + BotBrain.motion.travel(d, b.stamina)
	if
		speedOf(b) > Tune.get("Movement.WalkSpeed")
		and d / speedOf(b) * Config.Stamina.SprintCostPerSecond >= b.stamina
	then
		t += Config.Bot.EmptySprintPenalty
	end
	return t
end

local function reachW(w: World, b: BotView, goal: Vector3, at: number): boolean
	return BotBrain.motion.reaches(b.pos, goal, b.stamina, reactionOf(w), w.now, at)
end

local function baseTaskAt(goal: Vector3, side: number, now: number): Task
	return { kind = "base", goal = goal, goalAt = now + 3, facing = BotBrain.netFacing(side) }
end

local function baseTask(b: BotView, teamSize: number, now: number): Task
	return baseTaskAt(BotBrain.baseSpot(b.side, b.slot, teamSize), b.side, now)
end

-- T-083 (6v6): the bot's court position (the slot itself when the caller doesn't track rotation).
local function positionOf(b: BotView): number
	return b.position or b.slot
end

-- 6v6 base spot for "defence" (perimeter) or "transition" (hitters to their approach spots, the setter to the
-- setter target, the back row to its defence spots).
function BotBrain.phaseSpot(b: BotView, phase: string): Vector3
	local pos = positionOf(b)
	if phase == "transition" then
		if b.role == "setter" then
			return BotTeam.setterTarget(b.side)
		end
		local opt = BotTeam.attackOption(b.role, pos)
		if opt then
			return BotTeam.approachSpot(b.side, opt)
		end
	end
	return BotTeam.defenceSpot(b.side, pos)
end

-- 6v6 base spots of a team (`mine`, one side) by bot id; "receive" = the serve-receive W (BotTeam.receiveSpots).
function BotBrain.phaseSpots(mine: { BotView }, phase: string): { [number]: Vector3 }
	if phase == "receive" and mine[1] then
		local members: { BotTeam.Member } = {}
		for _, b in mine do
			table.insert(members, { id = b.id, role = b.role, position = positionOf(b) })
		end
		return BotTeam.receiveSpots(mine[1].side, members)
	end
	local out: { [number]: Vector3 } = {}
	for _, b in mine do
		out[b.id] = BotBrain.phaseSpot(b, phase)
	end
	return out
end

-- Where each bot of a team stands when a rally starts (6v6: serving team in defence, receiving team in the W; else
-- T-081's base spots), by bot id.
function BotBrain.startSpots(mine: { BotView }, teamSize: number, serving: boolean): { [number]: Vector3 }
	if teamSize ~= 6 then
		local out: { [number]: Vector3 } = {}
		for _, b in mine do
			out[b.id] = BotBrain.baseSpot(b.side, b.slot, teamSize)
		end
		return out
	end
	return BotBrain.phaseSpots(mine, if serving then "defence" else "receive")
end

local function noise(w: World): number
	return BotBrain.frameNoise(w.rng) * w.dt * (1 - difficulty(w))
end

-- Aim error in degrees: +-`deg` scaled down to 0 at difficulty 1.
local function aimNoise(w: World, deg: number): number
	return BotBrain.range(w.rng, -deg, deg) * (1 - difficulty(w))
end

-- The receive press for an intercept in the box at `t` (BotBrain.receiveIntercept's sample) by a root at `root` facing
-- `facing`; `jitter` = the frame noise (0 at difficulty 1). Bot.ReceiveAtSweet 0 (or no box root: the old exact point):
-- t - 0.05 + jitter, a buffered press whose touch is the box entry. T-260 (A-262) 1: the ball centre's nearest moment
-- to the platform's sweet point inside the same box window (receiveWindowEnd at Bot.ReceiveBoxMargin, receivePressT),
-- + jitter, clamped to that window: the ball is in the box at the press, so the touch is at the press (one press per
-- ball: the task carries one pressAt, the driver clears it when it fires).
function BotBrain.receivePressAt(
	traj: Trajectory.Trajectory?,
	t: number,
	root: Vector3?,
	facing: Vector3,
	jitter: number
): number
	if root == nil or traj == nil or Tune.get("Bot.ReceiveAtSweet") < 0.5 then
		return t - 0.05 + jitter
	end
	local tTo = BotBrain.receiveWindowEnd(traj, root, facing, t, Tune.get("Bot.ReceiveBoxMargin"))
	local at = BotBrain.receivePressT(traj, root, facing, t, tTo, BotBrain.receiveSweet(root, facing))
	return math.clamp(at + jitter, t, tTo)
end

-- A receive at ball contact `p` (time `t`) passed toward `target`. `root` (R-063 fix 1) = where the root stands (the
-- box-aware intercept's root); nil = under the ball (the old exact point).
local function receiveTask(
	w: World,
	b: BotView,
	t: number,
	p: Vector3,
	target: Vector3,
	kind: string,
	root: Vector3?,
	sweet: boolean?
): Task
	local dir = TouchMath.flatUnit(flat(target) - flat(p)) or BotBrain.netFacing(b.side)
	-- T-260: the pass is aimed from where the touch happens (the sweet press's ball, Bot.ReceiveAtSweet 1; the box entry
	-- `p` at 0). The facing (the box) stays the entry's: the window was found for that box. No rng draw here.
	-- A-266: a sweet intercept (`sweet`, its root chosen for the press at `t`) touches at `p` itself.
	local pp = p
	if root and not sweet and Tune.get("Bot.ReceiveAtSweet") >= 0.5 then
		pp = Trajectory.positionAt(w.traj, BotBrain.receivePressAt(w.traj, t, root, dir, 0))
	end
	local aimDir = TouchMath.flatUnit(flat(target) - flat(pp)) or dir
	local d = flatDist(target, pp)
	local pitch, charge = pitchFor(
		d,
		Tune.get("Receive.ShortDistance"),
		Tune.get("Receive.LongDistance"),
		Tune.get("Receive.DistanceAtZeroCharge")
	)
	pitch = math.clamp(pitch + aimNoise(w, 3), 0, 90)
	local aim = TouchMath.rotateYaw(BotBrain.pitched(aimDir, pitch), aimNoise(w, 3))
	return {
		kind = kind,
		goal = Vector3.new((root or p).X, BotBrain.STANDING_Y, (root or p).Z),
		goalAt = t - 0.1,
		facing = dir,
		pressKind = "Receive",
		pressAt = if sweet
				and root
				and w.traj
			then BotBrain.receiveSweetPressAt(w.traj, t, root, dir, noise(w))
			else BotBrain.receivePressAt(w.traj, t, root, dir, noise(w)),
		aim = aim,
		charge = charge,
		stanceFrom = t - BotBrain.STANCE_LEAD,
	}
end

-- R-063 fix 1: receive by the box ---------------------------------------------------------------------------------

-- The values s with |c - s * u| <= h (an interval; nil = none). u ~ 0 → every s if |c| <= h.
local function slabRange(c: number, u: number, h: number): (number?, number?)
	if math.abs(u) < 1e-9 then
		if math.abs(c) <= h then
			return -math.huge, math.huge
		end
		return nil, nil
	end
	local lo, hi = (c - h) / u, (c + h) / u
	if lo > hi then
		lo, hi = hi, lo
	end
	return lo, hi
end

-- The root (at BotBrain.STANDING_Y) nearest `from` (flat) whose receive box, facing `facing` (TouchMath.receiveBox,
-- hitbox x 1), holds the ball centre `p` with `margin` studs to spare inside each half-extent + the ball radius. nil =
-- no root does (the ball is outside the box's height band). The box follows the root's yaw only and is tilted about
-- its sideways axis, so moving the root along its right moves only the box-local X, and along its facing only the
-- local Y / Z: two independent intervals.
-- R-101 `bias` (studs, > 0; nil / <= 0 = the nearest root above): the sideways move stays the nearest (a side stretch is
-- human), but the forward move puts the ball `bias` in front of the root along the facing whenever the box allows it
-- (clamped to the box's interval otherwise): the ball's forward offset from the root = (p - r0) . f - c.
function BotBrain.receiveRoot(
	p: Vector3,
	from: Vector3,
	facing: Vector3,
	margin: number,
	bias: number?
): Vector3?
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	local r0 = Vector3.new(from.X, BotBrain.STANDING_Y, from.Z)
	local box, size = TouchMath.receiveBox(CFrame.new(r0, r0 + f), 1)
	local half = size / 2 + Vector3.one * (Config.Ball.Diameter / 2 - margin)
	if half.X < 0 or half.Y < 0 or half.Z < 0 then
		return nil
	end
	local right = f:Cross(Vector3.yAxis)
	local l = box:PointToObjectSpace(p)
	local o = box:PointToObjectSpace(r0)
	-- moving the root by a x right + c x f moves the ball's box-local point by -(a x uR + c x uF)
	local uR = box:PointToObjectSpace(r0 + right) - o
	local uF = box:PointToObjectSpace(r0 + f) - o
	local aLo, aHi = slabRange(l.X, uR.X, half.X)
	if not aLo or not aHi then
		return nil
	end
	local yLo, yHi = slabRange(l.Y, uF.Y, half.Y)
	local zLo, zHi = slabRange(l.Z, uF.Z, half.Z)
	if not yLo or not yHi or not zLo or not zHi then
		return nil
	end
	local cLo, cHi = math.max(yLo, zLo), math.min(yHi, zHi)
	if cLo > cHi then
		return nil
	end
	local a = math.clamp(0, aLo, aHi)
	local c = if bias and bias > 0
		then math.clamp((p - r0):Dot(f) - bias, cLo, cHi)
		else math.clamp(0, cLo, cHi)
	local root = r0 + right * a + f * c
	return Vector3.new(root.X, BotBrain.STANDING_Y, root.Z)
end

-- R-094: whether the receive box of a root at `root` facing `facing` holds the ball centre `p` with `margin` to spare
-- (receiveRoot's own test).
function BotBrain.receiveHolds(p: Vector3, root: Vector3, facing: Vector3, margin: number): boolean
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	local r0 = Vector3.new(root.X, BotBrain.STANDING_Y, root.Z)
	local box, size = TouchMath.receiveBox(CFrame.new(r0, r0 + f), 1)
	local half = size / 2 + Vector3.one * (Config.Ball.Diameter / 2 - margin)
	local l = box:PointToObjectSpace(p)
	return math.abs(l.X) <= half.X + 1e-9
		and math.abs(l.Y) <= half.Y + 1e-9
		and math.abs(l.Z) <= half.Z + 1e-9
end

-- R-094 / R-097: a ball a bot may play has its centre on our side (`side` = our court's X sign; BotTeam.NET_PLAY_EPS).
-- The planner's intercept and the miss audit (BotTeam.missAudit) use this one rule.
function BotBrain.netPlayable(p: Vector3, side: number): boolean
	return BotTeam.netPlayable(p, side)
end

-- R-094: the root that plays `p` kept >= NET_CLEAR off the net: `root` as it is when it already is; else moved straight
-- back to NET_CLEAR, kept only if that box still holds the ball with `margin` (receiveHolds). nil = refused.
function BotBrain.netClampRoot(
	root: Vector3,
	p: Vector3,
	facing: Vector3,
	margin: number,
	side: number
): Vector3?
	if root.X * side >= BotBrain.NET_CLEAR then
		return root
	end
	local clamped = Vector3.new(side * BotBrain.NET_CLEAR, root.Y, root.Z)
	if BotBrain.receiveHolds(p, clamped, facing, margin) then
		return clamped
	end
	return nil
end

-- `sweet` (T-260 / A-266, Bot.ReceiveAtSweet 1 only): the root was chosen for the press at `t` (receiveSweetIntercept):
-- the receive presses at `t` itself (receiveSweetPressAt), not at receivePressAt's sweet point of the entry's window.
export type Intercept = { t: number, ball: Vector3, root: Vector3, cost: number, sweet: boolean? }

BotBrain.INTERCEPT_STEP = 1 / 60 -- s between the receive intercept's samples of the ball's path

-- R-063 fix 1: the earliest receive a bot starting at `from` can make. Samples the ball's descent every
-- INTERCEPT_STEP from now + the reaction (as the old exact point) to `untilT` or the floor contact; for each in-box-band sample
-- the nearest root (BotBrain.receiveRoot, facing `target` from the ball as receiveTask does, Bot.ReceiveBoxMargin)
-- on our side (`side`, inside the court + 8; R-097: the ball centre on our side (BotTeam.netPlayable), the root
-- kept >= NET_CLEAR by BotBrain.netClampRoot). The first whose `costOf(root)` (s from now) is <= t - 0.1 - now
-- (receiveTask's goalAt) wins. nil = none.
-- R-101 (Bot.ReceiveFrontBias > 0): each sample tries the root with the ball `bias` in front first (receiveRoot's
-- `bias`), then the nearest root for the same sample, so a preference never loses a reachable ball. The box is tilted
-- back edge high, so on a serve the earliest in-band sample is the top of the band, where only the back edge holds the
-- ball (behind the body, whatever the root). So a makeable sample with the ball behind the root (forward offset < 0)
-- is kept as the fallback while the scan looks up to Bot.ReceiveFrontWait s (A-091 TUNE) further for one with the ball in front
-- (offset >= 0); none → the fallback (the earliest makeable, as at bias 0). Bias 0 = the earliest makeable nearest root.
function BotBrain.receiveIntercept(
	traj: Trajectory.Trajectory,
	from: Vector3,
	now: number,
	untilT: number,
	side: number,
	target: Vector3,
	costOf: (Vector3) -> number
): Intercept?
	if Tune.get("Bot.ReceiveAtSweet") >= 0.5 then
		-- T-260 (A-266) item 4: no makeable sweet candidate → the entry root below (its press: receivePressAt)
		local sweet = BotBrain.receiveSweetIntercept(traj, now, untilT, side, target, costOf)
		if sweet then
			return sweet
		end
	end
	local margin = Tune.get("Bot.ReceiveBoxMargin")
	local bias = Tune.get("Bot.ReceiveFrontBias")
	local frontWait = Tune.get("Bot.ReceiveFrontWait")
	local step = BotBrain.INTERCEPT_STEP
	local hl, hw = Court.halfLength() + 8, Court.halfWidth() + 8
	local floorY = BallSim.floorContactY()
	local t = now + BotLimits.reaction()
	local prevY = Trajectory.positionAt(traj, t).Y
	local fallback: Intercept? = nil -- R-101: the earliest makeable sample, ball behind the root
	for _ = 1, 1200 do
		t += step
		if t >= untilT then
			return fallback
		end
		local p = Trajectory.positionAt(traj, t)
		if p.Y < floorY then
			return fallback
		end
		if fallback and t > fallback.t + frontWait + 1e-9 then
			return fallback
		end
		local descending = p.Y < prevY
		prevY = p.Y
		if descending and BotBrain.netPlayable(p, side) and math.abs(p.X) <= hl and math.abs(p.Z) <= hw then
			local facing = TouchMath.flatUnit(flat(target) - flat(p)) or BotBrain.netFacing(side)
			for pass = if bias > 0 then 1 else 2, 2 do
				local root = BotBrain.receiveRoot(p, from, facing, margin, if pass == 1 then bias else nil)
				root = if root then BotBrain.netClampRoot(root, p, facing, margin, side) else nil
				if root and math.abs(root.X) <= hl and math.abs(root.Z) <= hw then
					local cost = costOf(root)
					if cost <= t - 0.1 - now then
						local ic = { t = t, ball = p, root = root, cost = cost }
						if bias <= 0 or (flat(p) - flat(root)):Dot(facing) >= 0 then
							return ic
						end
						if not fallback then
							fallback = ic
						end
					end
				end
			end
		end
	end
	return fallback
end

-- T-260 (A-266) items 1-3, Bot.ReceiveAtSweet 1: the root chosen for the press. The samples receiveIntercept scans
-- (every INTERCEPT_STEP from now + the reaction to `untilT` / the floor contact, descending, the ball centre on our
-- side and inside the court + 8), in the same order; a sample is a sweet candidate when its ball centre is within
-- Bot.ReceiveSweetBand of the sweet height (STANDING_Y + Bot.ReceiveSweet.up). Its root puts the ball over the sweet
-- point: flat(ball) - facing x ReceiveSweet.fwd at STANDING_Y (facing = flatUnit(target - ball) else the net
-- facing, receiveTask's rule), then netClampRoot. Makeable when the root is inside the court + 8, `costOf(root)` <=
-- t - 0.1 - now (receiveTask's goalAt), and the root's box holds the ball (receiveHolds, Bot.ReceiveBoxMargin). R-101
-- (Bot.ReceiveFrontBias > 0): a makeable candidate with the ball behind the root (only after a net clamp) is kept as
-- the fallback while the scan looks Bot.ReceiveFrontWait s further for one in front, as receiveIntercept. The earliest
-- makeable candidate wins (`sweet` = true); nil = none (the caller falls back to the entry root).
function BotBrain.receiveSweetIntercept(
	traj: Trajectory.Trajectory,
	now: number,
	untilT: number,
	side: number,
	target: Vector3,
	costOf: (Vector3) -> number
): Intercept?
	local margin = Tune.get("Bot.ReceiveBoxMargin")
	local bias = Tune.get("Bot.ReceiveFrontBias")
	local frontWait = Tune.get("Bot.ReceiveFrontWait")
	local band = Tune.get("Bot.ReceiveSweetBand")
	local fwd = Config.Bot.ReceiveSweet.fwd
	local sweetY = BotBrain.STANDING_Y + Config.Bot.ReceiveSweet.up
	local step = BotBrain.INTERCEPT_STEP
	local hl, hw = Court.halfLength() + 8, Court.halfWidth() + 8
	local floorY = BallSim.floorContactY()
	local t = now + BotLimits.reaction()
	local prevY = Trajectory.positionAt(traj, t).Y
	local fallback: Intercept? = nil
	for _ = 1, 1200 do
		t += step
		if t >= untilT then
			return fallback
		end
		local p = Trajectory.positionAt(traj, t)
		if p.Y < floorY then
			return fallback
		end
		if fallback and t > fallback.t + frontWait + 1e-9 then
			return fallback
		end
		local descending = p.Y < prevY
		prevY = p.Y
		if
			descending
			and math.abs(p.Y - sweetY) <= band + 1e-9
			and BotBrain.netPlayable(p, side)
			and math.abs(p.X) <= hl
			and math.abs(p.Z) <= hw
		then
			local facing = TouchMath.flatUnit(flat(target) - flat(p)) or BotBrain.netFacing(side)
			local root: Vector3? = Vector3.new(p.X, BotBrain.STANDING_Y, p.Z) - facing * fwd
			root = BotBrain.netClampRoot(root :: Vector3, p, facing, margin, side)
			if
				root
				and math.abs(root.X) <= hl
				and math.abs(root.Z) <= hw
				and BotBrain.receiveHolds(p, root, facing, margin)
			then
				local cost = costOf(root)
				if cost <= t - 0.1 - now then
					local ic = { t = t, ball = p, root = root, cost = cost, sweet = true }
					if bias <= 0 or (flat(p) - flat(root)):Dot(facing) >= 0 then
						return ic
					end
					if not fallback then
						fallback = ic
					end
				end
			end
		end
	end
	return fallback
end

-- T-260 (A-266) item 3: the start of the receive box window that holds the ball at `t`: the earliest INTERCEPT_STEP
-- sample back from `t` (t - k x step) from which every sample up to `t` is in the box of `root` facing `facing` with
-- `margin` (receiveHolds); `t` when the sample before it is out (or the ball is out at `t`). At most `maxSpan` s
-- (default 2) back.
function BotBrain.receiveWindowStart(
	traj: Trajectory.Trajectory,
	root: Vector3,
	facing: Vector3,
	t: number,
	margin: number,
	maxSpan: number?
): number
	local step = BotBrain.INTERCEPT_STEP
	local first = t
	local n = math.floor((maxSpan or 2) / step + 0.5)
	for i = 1, n do
		local ti = t - i * step
		if not BotBrain.receiveHolds(Trajectory.positionAt(traj, ti), root, facing, margin) then
			break
		end
		first = ti
	end
	return first
end

-- T-260 (A-266) item 3: the press of a sweet intercept (`sweet` = true) at `t`: t + `jitter` clamped into that root's
-- box window [receiveWindowStart, receiveWindowEnd] (Bot.ReceiveBoxMargin), so the ball is in the box at the press and
-- the touch is at the press (judged at the action time). One press per ball (the task carries one pressAt).
function BotBrain.receiveSweetPressAt(
	traj: Trajectory.Trajectory,
	t: number,
	root: Vector3,
	facing: Vector3,
	jitter: number
): number
	if jitter == 0 then
		return t
	end
	local margin = Tune.get("Bot.ReceiveBoxMargin")
	local lo = BotBrain.receiveWindowStart(traj, root, facing, t, margin)
	local hi = BotBrain.receiveWindowEnd(traj, root, facing, t, margin)
	return math.clamp(t + jitter, lo, math.max(lo, hi))
end

-- T-260 (A-262): the receive platform's sweet point (Bot.ReceiveSweet: the forearm-mid in the root frame, from the
-- ReceiveContact pose's FK, tools/receive_sweet) for a root at `root` (any Y: the planner's roots stand at STANDING_Y)
-- facing `facing` (flat).
function BotBrain.receiveSweet(root: Vector3, facing: Vector3): Vector3
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	local s = Config.Bot.ReceiveSweet
	return Vector3.new(root.X, BotBrain.STANDING_Y, root.Z) + f * s.fwd + Vector3.yAxis * s.up
end

-- T-260: the end of the receive box window that starts at `tFrom` (the intercept's in-box sample): the last
-- INTERCEPT_STEP sample from `tFrom` on whose ball centre the box of `root` facing `facing` still holds with `margin`
-- (BotBrain.receiveHolds, the intercept's own test), minus one INTERCEPT_STEP (never before `tFrom`). The scan stops at
-- the first sample out of the box (the window is the one the ball is in at `tFrom`), at the floor contact or after
-- `maxSpan` s (default 2).
function BotBrain.receiveWindowEnd(
	traj: Trajectory.Trajectory,
	root: Vector3,
	facing: Vector3,
	tFrom: number,
	margin: number,
	maxSpan: number?
): number
	local step = BotBrain.INTERCEPT_STEP
	local floorY = BallSim.floorContactY()
	local last = tFrom
	local n = math.floor((maxSpan or 2) / step + 0.5)
	for i = 1, n do
		local t = tFrom + i * step
		local p = Trajectory.positionAt(traj, t)
		if p.Y < floorY or not BotBrain.receiveHolds(p, root, facing, margin) then
			break
		end
		last = t
	end
	return math.max(tFrom, last - step)
end

-- T-260 (A-262): the press time in [tFrom, tTo] (the receive box window of `root` facing `facing`) whose ball centre is
-- nearest `sweet` (BotBrain.receiveSweet): the INTERCEPT_STEP scan (ties → the earlier sample), then a golden-section
-- refine on the bracket one step either side of the best sample, clamped to the window (well inside 1/240 s of the
-- nearest point; the distance along one ball arc is unimodal over two steps). `root` / `facing` are the window's (the
-- caller's box); only `sweet` is measured here.
function BotBrain.receivePressT(
	traj: Trajectory.Trajectory,
	_root: Vector3,
	_facing: Vector3,
	tFrom: number,
	tTo: number,
	sweet: Vector3
): number
	if tTo <= tFrom then
		return tFrom
	end
	local function d2(t: number): number
		local p = Trajectory.positionAt(traj, t)
		local dx, dy, dz = p.X - sweet.X, p.Y - sweet.Y, p.Z - sweet.Z
		return dx * dx + dy * dy + dz * dz
	end
	local step = BotBrain.INTERCEPT_STEP
	local best, bestD = tFrom, d2(tFrom)
	local n = math.ceil((tTo - tFrom) / step - 1e-9)
	for i = 1, n do
		local t = math.min(tFrom + i * step, tTo)
		local d = d2(t)
		if d < bestD - 1e-12 then
			best, bestD = t, d
		end
	end
	local lo, hi = math.max(tFrom, best - step), math.min(tTo, best + step)
	local phi = (math.sqrt(5) - 1) / 2
	local a, b = hi - phi * (hi - lo), lo + phi * (hi - lo)
	local da, db = d2(a), d2(b)
	for _ = 1, 40 do
		if hi - lo < 1e-6 then
			break
		end
		if da <= db then
			hi, b, db = b, a, da
			a = hi - phi * (hi - lo)
			da = d2(a)
		else
			lo, a, da = a, b, db
			b = lo + phi * (hi - lo)
			db = d2(b)
		end
	end
	local t = (lo + hi) / 2
	-- the refine never moves off a sample it can't beat (a tie keeps the earlier sample)
	if d2(t) < bestD - 1e-12 then
		return t
	end
	return best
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

-- The set direction and aim (no noise) from `p` toward `target`.
function BotBrain.setAim(p: Vector3, target: Vector3, side: number): (Vector3, Vector3)
	local dir = BotBrain.setDirection(p, target, side)
	local pitch =
		pitchFor(flatDist(target, p), Tune.get("Set.ShortDistance"), Tune.get("Set.LongDistance"), 1)
	return dir, BotBrain.pitched(dir, pitch)
end

-- T-096 part 3: a set by tempo for the set task (BotBrain.tempoLaunch's look + charge, the flight time it takes).
-- `at` / `power` (the setter-call rule): the set's planned contact time (BotBrain.setContact) and touch power
-- (BotBrain.setPower); chooseSet fills them, nil = the contact / power are unknown (no called attack).
export type TempoPlan = {
	tempo: string,
	look: Vector3,
	charge: number,
	flight: number,
	target: Vector3,
	at: number?,
	power: number?,
}

-- T-236 part B (human 2:12 AM PST Dec 7: "a quick should always be a full power set if the bot setting is not able to
-- reach full power it should be as much charge as it can possibly achieve in that instance"): every Quick, called or
-- chosen, human or bot hitter, is the set at charge 1 (at the touch `power`) whose look is the flattest that passes the
-- hitter's point `target` (TouchMath.setLookAtCharge, part C); its flight is an output (plan.flight = the real seconds
-- to `target`), not Set.TempoQuick. `accept` (optional) = a rule the plan must also pass (humanSet: not over the net
-- before the point, T-238): when charge 1 fails it, the highest charge that passes both (CHARGE_STEPS down from 1, then
-- bisected between the last fail and the first pass). nil when charge 1 can't reach `target`: no lower charge reaches
-- farther (a slower set at any look; the QuickLaunch spec's subset row), so the lower charges aren't tried. Bots apply
-- the charge at contact (no SetCharge hold): there is no hold cap here (PERFECT BOTS).
-- Mutation hook (tests only): the old fixed-flight Quick (Set.TempoQuick through setLaunchFor).
BotBrain._fixedQuickForTests = false
BotBrain.QUICK_CHARGE_STEPS = 20
BotBrain.QUICK_CHARGE_BISECT = 8
function BotBrain.quickLaunch(
	contact: Vector3,
	target: Vector3,
	power: number?,
	accept: ((TempoPlan) -> boolean)?
): TempoPlan?
	local function at(charge: number): TempoPlan?
		local look, flight = TouchMath.setLookAtCharge(contact, target, charge, power)
		if look == nil or flight == nil then
			return nil
		end
		local plan: TempoPlan =
			{ tempo = "Quick", look = look, charge = charge, flight = flight, target = target }
		return plan
	end
	local full = at(1)
	if full == nil then
		return nil
	end
	if accept == nil or accept(full) then
		return full
	end
	local okFn = accept :: (TempoPlan) -> boolean
	local function ok(charge: number): TempoPlan?
		local plan = at(charge)
		if plan and okFn(plan) then
			return plan
		end
		return nil
	end
	local n = BotBrain.QUICK_CHARGE_STEPS
	for i = n - 1, 1, -1 do
		local lo = i / n
		local found = ok(lo)
		if found then
			-- the highest passing charge lies in [lo, lo + 1 / n): bisect it
			local hi = (i + 1) / n
			for _ = 1, BotBrain.QUICK_CHARGE_BISECT do
				local mid = (lo + hi) / 2
				local m = ok(mid)
				if m then
					lo, found = mid, m
				else
					hi = mid
				end
			end
			return found
		end
	end
	return nil
end

-- T-096 part 3 (tempo = timing, human 8:20 PM): the look + charge a set from `contact` needs to pass the hitter's
-- contact point `target` exactly Set.Tempo<tempo> s later, through the player's own set (TouchMath.setLaunchFor at
-- `power`, default 1); nil when that tempo can't reach it (never "set it short").
-- T-236 part B: a "Quick" is not a fixed flight: BotBrain.quickLaunch (charge 1, the flattest look). Medium / High keep
-- their Set.Tempo<tempo> flight.
function BotBrain.tempoLaunch(contact: Vector3, target: Vector3, tempo: string, power: number?): TempoPlan?
	if tempo == "Quick" and not BotBrain._fixedQuickForTests then
		return BotBrain.quickLaunch(contact, target, power)
	end
	local flight = TouchMath.setTempoTime(tempo) -- T-140: the tempo's flight in ball time (Set.Tempo<tempo> / TimeScale)
	local look, charge = TouchMath.setLaunchFor(contact, target, flight, power)
	if not look or not charge then
		return nil
	end
	local plan: TempoPlan =
		{ tempo = tempo :: string, look = look, charge = charge, flight = flight, target = target }
	return plan
end

-- A-116 step 2 (Bot.SetByTempo 1): the tempo set to the hitter's point `point` (its XZ) aimed at the full spike's hand
-- (BotBrain.fullHitY), capped by the set's reach: when no set at `power` passes that high over the point at the
-- tempo's time, the highest it can pass (bisected down to BotBrain.setHitY, the half-charge hand) less
-- Ball.Diameter / 2. Never below setHitY: nil when even that is out of reach (the same options as at setHitY).
-- T-223: `topY` = another aim height (a human hitter's: BotBrain.humanHitY); nil = the full spike's hand.
BotBrain.TEMPO_BISECT = 24
function BotBrain.tempoTarget(
	contact: Vector3,
	point: Vector3,
	tempo: string,
	power: number?,
	topY: number?
): TempoPlan?
	local function at(y: number): TempoPlan?
		return BotBrain.tempoLaunch(contact, Vector3.new(point.X, y, point.Z), tempo, power)
	end
	local full = topY or BotBrain.fullHitY()
	local plan = at(full)
	if plan then
		return plan
	end
	local lo, hi = BotBrain.setHitY(), full
	if lo >= hi or at(lo) == nil then
		return nil
	end
	-- the reachable heights over one point at one flight time are an interval (the launch is linear in the target)
	for _ = 1, BotBrain.TEMPO_BISECT do
		local mid = (lo + hi) / 2
		if at(mid) then
			lo = mid
		else
			hi = mid
		end
	end
	return at(math.max(lo - Config.Ball.Diameter / 2, BotBrain.setHitY()))
end

-- T-096 part 3 step 3 (A-108 (b) / A-109, Bot.SetByTempo 1): a pin option's tempo set. When the tempo can't put the
-- ball at the full spike's hand over the pin point `point`, the contact point slides along the net toward the setter
-- (`contact`'s Z) in BotBrain.PIN_SLIDE_STEP steps, up to Bot.PinSlideMax (and never past the setter), to the first
-- point the tempo reaches at the full hand; the hitter approaches that point. No such point: the pin's own capped
-- plan (tempoTarget), or, when the pin is out of reach even at setHitY, the first slid point the tempo reaches capped.
-- Never a shorter set at the same point. Returns the plan (nil = out of reach) and the slide in studs (0 = none).
-- Other options (middle / pipe) never slide.
BotBrain.PIN_SLIDE_STEP = 0.5
function BotBrain.pinSlideTarget(
	contact: Vector3,
	point: Vector3,
	tempo: string,
	power: number?,
	option: string
): (TempoPlan?, number)
	local plan = BotBrain.tempoTarget(contact, point, tempo, power)
	local full = BotBrain.fullHitY()
	if option ~= "outside" and option ~= "opposite" then
		return plan, 0
	end
	if plan and plan.target.Y >= full - 1e-6 then
		return plan, 0
	end
	local gap = contact.Z - point.Z
	local maxSlide = math.min(Tune.get("Bot.PinSlideMax"), math.abs(gap))
	local dir = if gap >= 0 then 1 else -1
	local firstCapped: TempoPlan?, firstCappedSlide = nil, 0
	local steps = math.floor(maxSlide / BotBrain.PIN_SLIDE_STEP + 1e-9)
	for i = 1, steps do
		local s = i * BotBrain.PIN_SLIDE_STEP
		local z = point.Z + dir * s
		local atFull = BotBrain.tempoLaunch(contact, Vector3.new(point.X, full, z), tempo, power)
		if atFull then
			return atFull, s
		end
		if plan == nil and firstCapped == nil then
			firstCapped = BotBrain.tempoTarget(contact, Vector3.new(point.X, point.Y, z), tempo, power)
			if firstCapped then
				firstCappedSlide = s
			end
		end
	end
	if plan then
		return plan, 0
	end
	return firstCapped, firstCappedSlide
end

-- T-096 part 3 step 3 (A-109's capped fall-back, Bot.SetByTempo 1): when no (hitter, tempo) option is reachable and
-- ready, the best set a player could make toward `point`: the flight time in [Set.TempoQuick, Set.TempoHigh]
-- (BotBrain.MAX_SET_GRID steps) whose launch through the hitting height over the point (setHitY) needs the least
-- speed, that launch's look (T-225: the lift inverted), and the charge for its speed at `power` (charge 1 when it
-- needs more than that look's full speed: the ball falls short of the point, as a player's would). Tempo "Max";
-- never faster than the full speed x power.
BotBrain.MAX_SET_GRID = 0.01
function BotBrain.maxSet(contact: Vector3, point: Vector3, power: number?): TempoPlan?
	local p = power or 1
	if not (p > 0) then
		return nil
	end
	local g, k = BallSim.feelFor("Set")
	local target = Vector3.new(point.X, BotBrain.setHitY(), point.Z)
	-- T-140: the grid in ball time (bounds and step / TimeScale), so it visits the TimeScale 1 shapes, only slower.
	local s = BallSim.timeScale()
	local lo, hi = Tune.get("Set.TempoQuick"), Tune.get("Set.TempoHigh")
	local bestV: Vector3? = nil
	local bestF = lo / s
	local n = math.floor((hi - lo) / BotBrain.MAX_SET_GRID + 1e-9)
	for i = 0, n do
		local f = (lo + i * BotBrain.MAX_SET_GRID) / s
		local v0 = BallSim.solveLaunch(contact, target, f, g, k)
		local m = v0.Magnitude
		if m == m and m > 1e-9 and (bestV == nil or m < (bestV :: Vector3).Magnitude) then
			bestV, bestF = v0, f
		end
	end
	if bestV == nil then
		return nil
	end
	local v = bestV :: Vector3
	-- T-225: the look whose lifted set launches along v (the solved path; its full speed bounds the charge)
	local look = TouchMath.setLookFor(v.Unit) or v.Unit
	local charge = TouchMath.setChargeFor(v.Magnitude / p, TouchMath.pitchDegrees(look)) -- T-140: ball-time set speeds
	return { tempo = "Max", look = look, charge = charge, flight = bestF, target = target }
end

-- R-148: the touch power the server will build `setter`'s Set at, contact at game time `tc`: the client's guess
-- (TouchMath.predictTouchPower, SpendForTouch x Zone power) from the bot's visible stamina and replicated Zone end.
-- An exhausted setter plans at Stamina.ExhaustedPowerMultiplier (fewer reachable tempos, never a short set), a
-- Zone setter at Zone.PowerMultiplier (a lower charge).
function BotBrain.setPower(setter: BotView, tc: number): number
	return TouchMath.predictTouchPower(
		setter.stamina,
		Config.Stamina.SetCost,
		Zone.activeAt(setter.zoneUntil, tc)
	)
end

-- T-096 part 3: where a set planned at `tS` really leaves from. The setter stands at its goal under `p` facing `facing`;
-- the Set fires when the falling ball first enters its set box (Zone multiplier 1), or at the press (tS - 0.03) if
-- the ball is already inside then. Measured without this: every tempo set left ~1.37 studs above the plan's `p` and
-- passed that far over the hitter's point. Returns the contact time and point (`tS`, `p` when the box is never met).
-- T-137: `jump` = a jump set's take-off (`at`, launch `vy0`): the root rides the jump (BotBrain.rise) from then on.
export type SetJump = { at: number, vy0: number }
function BotBrain.setContact(
	traj: Trajectory.Trajectory,
	from: number,
	tS: number,
	p: Vector3,
	facing: Vector3,
	jump: SetJump?
): (number, Vector3)
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	local rootPos = Vector3.new(p.X, BotBrain.STANDING_Y, p.Z)
	local root = CFrame.lookAt(rootPos, rootPos + f)
	local press = tS - 0.03
	local step = 1 / 240
	local t0 = math.max(from, tS - 1)
	local prev = Trajectory.positionAt(traj, t0)
	local t = t0
	while t < tS do
		local t1 = math.min(t + step, tS)
		local cur = Trajectory.positionAt(traj, t1)
		if jump then
			local up = if t1 > jump.at then BotBrain.rise(jump.vy0, t1 - jump.at) else 0
			local rp = Vector3.new(p.X, BotBrain.STANDING_Y + up, p.Z)
			root = CFrame.lookAt(rp, rp + f)
		end
		local frac = TouchMath.setSweepFraction(prev, cur, root, 1, 0)
		if frac then
			local te = math.max(t + (t1 - t) * frac, press)
			return te, Trajectory.positionAt(traj, te)
		end
		prev, t = cur, t1
	end
	return tS, p
end

-- T-096 part 3: the set-by-tempo aim with the bot's aim error: the solved look's pitch +-3 deg and yaw +-2 deg (the
-- legacy set's error sizes), both 0 at difficulty 1.
local function tempoAim(w: World, look: Vector3): Vector3
	local flatDir = TouchMath.flatUnit(look) or Vector3.xAxis
	local pitch = math.deg(math.asin(math.clamp(look.Unit.Y, -1, 1))) + aimNoise(w, 3)
	return TouchMath.rotateYaw(BotBrain.pitched(flatDir, pitch), aimNoise(w, 2))
end

local function setTask(w: World, b: BotView, t: number, p: Vector3, target: Vector3, plan: TempoPlan?): Task
	if plan then
		local facing = TouchMath.flatUnit(plan.look) or BotBrain.netFacing(b.side)
		return {
			kind = "set",
			goal = Vector3.new(p.X, BotBrain.STANDING_Y, p.Z),
			goalAt = t - 0.1,
			facing = facing,
			pressKind = "Set",
			pressAt = t - 0.03 + noise(w),
			aim = tempoAim(w, plan.look),
			setCharge = plan.charge,
			tempo = plan.tempo,
			setTarget = plan.target,
			setFlight = plan.flight,
		}
	end
	local dir = BotBrain.setDirection(p, target, b.side)
	local pitch =
		pitchFor(flatDist(target, p), Tune.get("Set.ShortDistance"), Tune.get("Set.LongDistance"), 1)
	pitch = math.clamp(pitch + aimNoise(w, 3), 0, 90)
	return {
		kind = "set",
		goal = Vector3.new(p.X, BotBrain.STANDING_Y, p.Z),
		goalAt = t - 0.1,
		facing = dir,
		pressKind = "Set",
		pressAt = t - 0.03 + noise(w),
		aim = TouchMath.rotateYaw(BotBrain.pitched(dir, pitch), aimNoise(w, 2)),
	}
end

local function attackTask(
	w: World,
	b: BotView,
	a: AttackPlan,
	facing: Vector3,
	stillpoint: boolean,
	gridOffset: number?
): Task
	local n = noise(w)
	return {
		kind = "attack",
		goal = a.goal,
		goalAt = a.goalAt,
		facing = facing,
		pressKind = "Spike",
		pressAt = a.tc + noise(w),
		contactAt = a.tc,
		jumpAt = a.jumpAt + n,
		jumpCharge = a.charge,
		running = a.running,
		runFrom = if a.runFrom then a.runFrom + n else nil,
		airRelease = a.airRelease,
		stillpoint = stillpoint,
		targetSide = -b.side,
		gridOffset = gridOffset,
	}
end

-- T-136 part 2: a player's set call (w.call) for the bot setter `setter` planning the set at `t` from `p`. The target is
-- SetCall.target at the caller's lateral (the called tempo's depth; the same spot for every fall-back), the set the
-- T-096 tempo machinery's (BotBrain.tempoTarget: the full spike's hand, capped by the set's reach) at the setter's
-- planned contact and touch power, whatever Bot.SetByTempo says (the flag is for bot-to-bot play). The called tempo
-- first, then SetCall.order's fall-backs. Returns (target, caller id, plan, info); (nil, nil, nil, info) when no tempo
-- reaches the spot (the setter makes its own choice; info.note says so), all nil when the caller isn't on the team
-- or is the setter itself. Draws no rng.
function BotBrain.callSet(
	w: World,
	mine: { BotView },
	setter: BotView,
	t: number,
	p: Vector3,
	jump: SetJump?
): (Vector3?, number?, TempoPlan?, SetCall.Info?)
	local c = w.call
	if c == nil or c.caller == setter.id or not SetCall.valid(c.tempo) then
		return nil, nil, nil, nil
	end
	local caller: BotView? = nil
	for _, b in mine do
		if b.id == c.caller then
			caller = b
		end
	end
	if caller == nil then
		return nil, nil, nil, nil -- team-private: a call is only ever planned by the caller's own team
	end
	local target = SetCall.target(setter.side, caller.pos, c.tempo)
	-- T-223: a human caller's set goes tight to the net (BotBrain.humanSet: the first depth from humanNetDistance out to
	-- the called tempo's depth clear of the net plane until his point (T-238), per tempo of the order); the setter
	-- faces that first depth
	local human = BotBrain.humanHitter(caller)
	local face = if human
		then Vector3.new(setter.side * BotBrain.humanNetDistance(), target.Y, target.Z)
		else target
	local tc, contact = BotBrain.setContact(w.traj, w.now, t, p, flat(face) - flat(p), jump)
	local power = BotBrain.setPower(setter, tc)
	local traj = if human then w.traj else nil
	for _, tempo in SetCall.order(c.tempo) do
		local plan: TempoPlan?
		if human then
			plan = BotBrain.humanSet(
				w.traj,
				tc,
				contact,
				target.Z,
				tempo,
				power,
				setter.side,
				SetCall.depth(c.tempo)
			)
		else
			plan = BotBrain.tempoTarget(contact, target, tempo, power)
		end
		if plan then
			plan.at, plan.power = tc, power
			local info: SetCall.Info = {
				caller = c.caller,
				called = c.tempo,
				tempo = tempo,
				note = SetCall.note(c.tempo, tempo),
				contact = contact,
				at = tc,
				power = power,
				traj = traj,
				point = plan.target, -- T-230: the marker's point (the depth / lateral / height the set goes to)
			}
			local spot = if human then Vector3.new(plan.target.X, target.Y, plan.target.Z) else target
			return spot, c.caller, plan, info
		end
	end
	return nil,
		nil,
		nil,
		{
			caller = c.caller,
			called = c.tempo,
			tempo = c.tempo,
			note = SetCall.note(c.tempo, nil),
			contact = contact,
			at = tc,
			power = power,
			traj = traj,
		}
end

-- T-136 part 2 rule 2: the called target tracks the caller sideways until the setter's touch. Re-aims a called set
-- task (task.call with a planned tempo set) at SetCall.target for the caller's lateral now (`callerPos`), from the same
-- planned contact, tempo and power: the look, set charge and target change, nothing else (the setter's spot, facing
-- and press time stay; the aim has no noise: the caller's team plays at difficulty 1). A spot the tempo can't reach
-- keeps the last aim (the lock on the last feasible spot). Returns whether the aim changed. The touch consumes the
-- task (a new ball replans), which is the lock.
function BotBrain.trackCall(task: Task, callerPos: Vector3, side: number): boolean
	local info = task.call
	if
		info == nil
		or task.kind ~= "set"
		or task.setCharge == nil
		or info.note == SetCall.note(info.called, nil)
	then
		return false
	end
	local target = SetCall.target(side, callerPos, info.called)
	local old = task.setTarget
	local traj = info.traj -- T-223: a human caller's set (its depth is humanSet's, so only the lateral is compared)
	if old and (traj ~= nil or math.abs(old.X - target.X) < 1e-6) and math.abs(old.Z - target.Z) < 1e-6 then
		return false
	end
	local plan: TempoPlan?
	if traj then
		plan = BotBrain.humanSet(
			traj,
			info.at,
			info.contact,
			target.Z,
			info.tempo,
			info.power,
			side,
			SetCall.depth(info.called)
		)
	else
		plan = BotBrain.tempoTarget(info.contact, target, info.tempo, info.power)
	end
	if plan == nil then
		return false
	end
	task.aim = plan.look
	task.setCharge = plan.charge
	task.setTarget = plan.target
	task.setFlight = plan.flight -- T-236 part B: a Quick's flight changes with its point
	info.point = plan.target -- T-230: the marker follows the re-aim (BotService re-sends the call)
	return true
end

-- T-096 part 3 setter-call rule (human 1:25 PM: "the setter communicates with their team what sets they're going to
-- do and the team adjusts"): the called set's planned path from the setter's planned contact, built by the server's
-- own set (TouchMath.buildSet with the call's look + charge at its planned touch power) on the live ball `traj`. nil
-- when the plan has no contact time (a legacy set).
function BotBrain.calledSet(traj: Trajectory.Trajectory, plan: TempoPlan): Trajectory.Trajectory?
	local at = plan.at
	if at == nil then
		return nil
	end
	return TouchMath.buildSet(traj, at, plan.look, plan.look, false, plan.power or 1, plan.charge)
end

-- T-223 (human 8:40 AM PST Dec 6: "have the bots make it on the net not so much that its over but so that when i jump
-- forward into the net to spike the ball isnt behind me"; 8:58: "the height of the ball should always be at the top of
-- my hitbox"). A set to a HUMAN hitter (bot hitters are unchanged):
--   * goes BotBrain.humanNetDistance() off the net (SetCall.HumanNetDistance: the spike hand of a root flush against
--     the NetWall, floored so the ball is clear of the plane), for every tempo, called or chosen;
--   * arrives at BotBrain.humanHitY(): the top of the spike sphere at a full-charge jump's hand, the ball centre
--     (radius + 0.3) inside it;
--   * reaches that point before it can go over (T-238, human 2:18 AM PST Dec 7: "its fine if the set goes over like a
--     quick set as long as it gets to my position if it goes over and is missed by me thats a hitter error this should
--     apply to other sets aswell"; was: never over for the whole flight, replaced): its untouched path
--     (BotBrain.setOverBeforePoint) must not touch the net plane from the set contact to the planned point's time; after
--     that, crossing is the hitter's miss. A depth that breaks it steps out by HUMAN_DEPTH_STEP up to the hitter's old
--     depth (BotBrain.humanSet: the guard's fall-back), then the caller's order / the option's next tempo.
-- Mutation hooks (tests only): the human branch off (every hitter gets the bot set), the before-the-point guard off (T-238).
BotBrain._humanSetOffForTests = false
BotBrain._overBeforePointOffForTests = false
BotBrain.HUMAN_DEPTH_STEP = 0.5
BotBrain.HUMAN_FALLBACK_TEMPOS = { "High", "Medium", "Quick" } -- the no-option fall-back's order (slowest first)

-- The human hitter's set depth off the net (studs), never under the ball's clearance (Ball.Diameter / 2 + 0.3).
function BotBrain.humanNetDistance(): number
	return math.max(Tune.get("SetCall.HumanNetDistance"), Config.Ball.Diameter / 2 + 0.3)
end

-- The human hitter's set height: the top of the spike sphere (Spike.HitboxRadius, Zone multiplier 1) around the full
-- spike's hand (BotBrain.fullHitY), less the ball radius + 0.3, so the ball centre is just inside the sphere's top.
function BotBrain.humanHitY(): number
	return BotBrain.fullHitY() + Tune.get("Spike.HitboxRadius") - (Config.Ball.Diameter / 2 + 0.3)
end

-- T-238: whether a set's untouched path `path` (from its contact, X sign `side` = the setting team's court) touches the
-- net plane before the hitter's point: at any time from the contact to `tPoint` (the planned contact, plan.at +
-- plan.flight) its near surface reaches the plane (X * side <= radius). Height is not tested: below the tape the plane
-- is the net itself, above it a touch is over. After `tPoint` the path may cross (a missed set is the hitter's error).
-- A set's X is monotonic today (drag along the velocity, the Set's spin straight down), so with the point on our side
-- this holds by construction; the check samples the whole interval (both ends + every PLANE_STEP) anyway, a cheap guard
-- against a future feel change (HumanSet.spec cross-checks a 1/480 s sample).
BotBrain.PLANE_STEP = 1 / 120
function BotBrain.setOverBeforePoint(path: Trajectory.Trajectory, side: number, tPoint: number): boolean
	if BotBrain._overBeforePointOffForTests then
		return false
	end
	local r = BallSim.radius()
	local t0 = path.t0
	local n = math.max(1, math.ceil((tPoint - t0) / BotBrain.PLANE_STEP))
	for i = 0, n do
		local t = t0 + (tPoint - t0) * i / n
		if Trajectory.positionAt(path, t).X * side <= r then
			return true
		end
	end
	return false
end

-- The set to a human hitter at lateral `z` on side `side`, tempo `tempo`, from the planned contact (`traj` = the ball
-- the setter meets, `at` / `contact` / `power` its planned touch): the first depth of humanNetDistance(), + 0.5, ...,
-- up to `oldDepth` (the bot hitter's depth, always tried last) whose tempo plan reaches humanHitY (no capped plan: the
-- human's "always at the top of my hitbox") and doesn't touch the net plane before it (setOverBeforePoint). Returns the plan (plan.at / .power
-- filled) and its depth; nil = no depth works at this tempo.
function BotBrain.humanSet(
	traj: Trajectory.Trajectory,
	at: number,
	contact: Vector3,
	z: number,
	tempo: string,
	power: number,
	side: number,
	oldDepth: number
): (TempoPlan?, number?)
	local d0 = BotBrain.humanNetDistance()
	local depths: { number } = {}
	local d = d0
	while d < oldDepth - 1e-9 do
		table.insert(depths, d)
		d += BotBrain.HUMAN_DEPTH_STEP
	end
	table.insert(depths, math.max(oldDepth, d0))
	local topY = BotBrain.humanHitY()
	-- T-238's guard on a plan (plan.at / .power filled)
	local function clear(plan: TempoPlan): boolean
		plan.at, plan.power = at, power
		local path = BotBrain.calledSet(traj, plan)
		return path ~= nil and not BotBrain.setOverBeforePoint(path, side, at + plan.flight)
	end
	local quick = tempo == "Quick" and not BotBrain._fixedQuickForTests
	for _, depth in depths do
		if quick then
			-- T-236 part B: charge 1 at the flattest look through his point, else the highest charge the guard passes
			local plan = BotBrain.quickLaunch(contact, Vector3.new(side * depth, topY, z), power, clear)
			if plan then
				return plan, depth
			end
			continue
		end
		local plan = BotBrain.tempoTarget(
			contact,
			Vector3.new(side * depth, BotBrain.STANDING_Y, z),
			tempo,
			power,
			topY
		)
		-- "always at the top of my hitbox": a plan capped under it is out of reach at this tempo (the next one is tried)
		if plan and plan.target.Y >= topY - 1e-4 then
			plan.at, plan.power = at, power
			local path = BotBrain.calledSet(traj, plan)
			if path and not BotBrain.setOverBeforePoint(path, side, at + plan.flight) then
				return plan, depth
			end
		end
	end
	return nil, nil
end

-- Whether the set to hitter `h` takes the human branch (T-223): a human, and the hook not off.
function BotBrain.humanHitter(h: BotView): boolean
	return h.human == true and not BotBrain._humanSetOffForTests
end

-- The setter-call rule: the called hitter's attack plan on the called set's planned path `setTraj` (set contact
-- `plan.at`), made now, before the Set touch, so its run-up and jump charge can start before the ball is set. The same
-- run / stand choice as on a real set (chooseAttack on the hitter's grid). The hitter is timed to the tempo (human
-- 1:25 PM): its contacts start at the called point's time (`plan.at + plan.flight`) less Bot.CallEarly, never before
-- the replan on the real set would start them (reaction + 0.2 after the set contact) nor before the set contact +
-- `lead` (the aim commit's lead, BotBrain.aimCommitLead), so the aim is never committed on the pass. Without the tempo
-- bound the earliest contact met the set 0.2-0.5 s after the touch near the setter, a quick at every option (block
-- active at contact 97 -> 10 %, STATUS-B). nil = no attack meets the planned set.
-- T-236 part B: a Quick (a full-power set, 0.07-0.5 s to its point) is met at its point: its contacts start at the
-- point's time (`plan.at + plan.flight`), with neither the replan floor nor the aim lead (both are later than most
-- Quicks' points; the called attack is the only one that can meet them: the hitter is in the air at the set). Its aim
-- commit waits for the real set instead (BotDriver.commitAim: a called task's aim isn't committed on the pass).
function BotBrain.calledPlan(
	b: BotView,
	setTraj: Trajectory.Trajectory,
	plan: TempoPlan,
	now: number,
	facing: Vector3,
	offset: number?,
	lead: number?
): AttackPlan?
	local at = plan.at :: number
	local replan = BotLimits.reaction() + 0.2 -- the real-set replan's earliest contact after a plan
	local first = if plan.tempo == "Quick" and not BotBrain._fixedQuickForTests
		then at + plan.flight
		else at + math.max(replan, (lead or 0) + 1 / 60, plan.flight - Tune.get("Bot.CallEarly"))
	local floor = math.max(0, first - (now + replan))
	local untilT = at + plan.flight + 0.5
	return (chooseAttack(BotBrain.planAttack, b, setTraj, now, untilT, facing, floor + (offset or 0)))
end

-- The setter-call rule: whether a called attack task still meets the real set `traj` at `now`: its contact is still
-- to come and the real ball at its contact time is within Bot.CallKeep of the planned one.
function BotBrain.callHolds(task: Task?, traj: Trajectory.Trajectory, now: number): boolean
	if task == nil or task.kind ~= "attack" or task.callBall == nil or task.contactAt == nil then
		return false
	end
	local tc = task.contactAt :: number
	if tc <= now then
		return false
	end
	return (Trajectory.positionAt(traj, tc) - (task.callBall :: Vector3)).Magnitude
		<= Tune.get("Bot.CallKeep")
end

-- A dive at the ball's low point: the lunge's box (TouchMath.diveBox) meets the ball at ~70 % of the lunge.
-- diveTask's geometry without the press noise (no rng draw): the dive's start, press time and direction, or nil when
-- the bot can't make the start in time. T-097 part 2's reach gate asks this many times per read.
local function diveStart(
	w: World,
	b: BotView,
	traj: Trajectory.Trajectory,
	untilT: number
): (Vector3?, number?, Vector3?)
	local t, p = descendingAt(traj, 1.6, w.now, untilT, b.side)
	if not t or not p then
		return nil, nil, nil
	end
	local dir = TouchMath.flatUnit(flat(p) - flat(b.pos))
	if not dir then
		return nil, nil, nil
	end
	local into = Tune.get("Dive.Duration") * 0.7
	local start = flat(p) - dir * (DiveMath.lungeOffset(into) + Tune.get("Dive.BoxForward"))
	local diveAt = t - into
	if not reachW(w, b, start, diveAt) then
		return nil, nil, nil
	end
	return start, diveAt, dir
end

local function diveTask(w: World, b: BotView, traj: Trajectory.Trajectory, untilT: number): Task?
	local start, diveAt, dir = diveStart(w, b, traj, untilT)
	if not start or not diveAt or not dir then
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

-- R-108: the dive window on a fast low ball (a stuffed block rebound reaches the floor ~0.25 s after the block).
-- diveTask aims one dive only: 70 % of the lunge at the descent through 1.6. On a 70 studs/s rebound that dive has to
-- start before `now`, so nobody covers a ball a short lunge would play. This searches the whole low window instead:
-- ball samples every WINDOW_STEP until the floor / `untilT`, on our side and net-playable (BotBrain.netPlayable), with
-- the centre inside the dive box's height band (box centre BotBrain.diveY() - Dive.BoxDown +- half its height, R-153:
-- the lowered dive root; ball radius added, WINDOW_MARGIN off). For each sample, the shortest lunge straight at the
-- ball whose box (Dive.BoxForward ahead of the root, half its length - WINDOW_MARGIN deep) holds the ball, from where
-- the bot stands; a ball beyond the full lunge needs a run to the full-lunge start first. The dive must start after
-- now + reaction (reachW). The earliest sample that works wins. nil = no dive makes it.
-- R-108 / R-110: the touch kinds whose ball the dive window is searched on (when a bot has no receive and no
-- diveTask dive): a block rebound (Bot.BlockCoverWindow) and an attack, Spike / Feint (Bot.AttackCoverWindow).
function BotBrain.coverWindow(kind: string?): boolean
	if kind == "Block" then
		return Tune.get("Bot.BlockCoverWindow") >= 0.5
	end
	if kind == "Spike" or kind == "Feint" then
		return Tune.get("Bot.AttackCoverWindow") >= 0.5
	end
	return false
end
BotBrain.WINDOW_STEP = 1 / 240
BotBrain.WINDOW_MARGIN = 0.25
function BotBrain.windowDive(w: World, b: BotView, traj: Trajectory.Trajectory, untilT: number): Task?
	local margin = BotBrain.WINDOW_MARGIN
	local sphere = Tune.get("Dive.Shape") >= 0.5
	local radius = Tune.get("Dive.Radius")
	local halfL = (if sphere then radius else Tune.get("Dive.BoxSize.Length") / 2) - margin
	local halfH = if sphere then radius else Tune.get("Dive.BoxSize.Height") / 2
	local ballR = Config.Ball.Diameter / 2
	local boxY = BotBrain.diveY() - Tune.get("Dive.BoxDown") -- R-153: the lowered dive root
	local top, bottom = boxY + halfH + ballR - margin, boxY - halfH - ballR + margin
	local fwd, dist0, dur = Tune.get("Dive.BoxForward"), Tune.get("Dive.Distance"), Tune.get("Dive.Duration")
	local floorY = BallSim.floorContactY()
	local hl, hw = Court.halfLength() + 8, Court.halfWidth() + 8
	local t = w.now
	for _ = 1, 2400 do
		t += BotBrain.WINDOW_STEP
		if t >= untilT then
			return nil
		end
		local p = Trajectory.positionAt(traj, t)
		if p.Y < floorY then
			return nil
		end
		if
			p.Y <= top
			and p.Y >= bottom
			and BotBrain.netPlayable(p, b.side)
			and math.abs(p.X) <= hl
			and math.abs(p.Z) <= hw
		then
			local dir = TouchMath.flatUnit(flat(p) - flat(b.pos))
			if dir then
				local d = flatDist(b.pos, p)
				local need = math.max(d - halfL - fwd, 0)
				local start, into = flat(b.pos), 0
				if need <= dist0 then
					into = dur * (1 - math.sqrt(math.max(1 - need / dist0, 0)))
				else
					start = flat(p) - dir * (dist0 + fwd)
					into = dur
				end
				local diveAt = t - into
				if diveAt > w.now and reachW(w, b, start, diveAt) then
					return {
						kind = "dive",
						goal = Vector3.new(start.X, BotBrain.STANDING_Y, start.Z),
						goalAt = diveAt,
						facing = dir,
						diveAt = diveAt + noise(w),
						diveDir = dir,
					}
				end
			end
		end
	end
	return nil
end

-- R-063 fix 3 (Bot.DiveSearch >= 0.5): the dive search. diveTask tries one dive (the descent through 1.6, 70 % of the
-- lunge, straight at the ball from where the bot stands); a human can dive at a ball from any key direction at any
-- moment of the lunge (human 1:30 / 1:40 PM Nov 28). This searches:
--   * ball samples every DIVE_STEP from now until the floor / `untilT`, on our side (netPlayable), within the court
--     + 8, with the centre inside the dive box's height band (windowDive's band: the lowered dive root, R-153);
--   * DIVE_DIRS compass directions (the full circle, sideways along the net and back toward the baseline included)
--     plus the exact flat bearing from the bot to that sample;
--   * every lunge frame u = Duration x i / ceil(Duration x 60), i = 1 .. n (the box is live from the dive start).
-- For each (sample, direction, u) the dive box at u (root = start + dir x lungeOffset(u); centre Dive.BoxForward ahead,
-- Dive.BoxSide to the right; TouchMath.diveBox's layout) must hold the ball with WINDOW_MARGIN to spare (flat half
-- extents minus the margin, no ball radius: windowDive's rule; the Sphere shape's flat circle at the sample's height).
-- The start is the point of that valid region nearest the bot. It must be on the court + 8, the lunge (start and
-- root at u) >= NET_CLEAR off the net on our side (BotDriver.lungeRoot would clamp it), the press after `now`, and
-- the bot must reach the start by the press (reachW). Cost = arrival(start) + Bot.DivePenalty, as a receive's cost
-- is its arrival at its root. Returns the cheapest option per direction slot (1 .. DIVE_DIRS = compass, DIVE_DIRS + 1
-- = the bearing); ties keep the earliest sample, then the shortest lunge. Pure, no rng draw.
export type DiveOption = {
	slot: number,
	dir: Vector3,
	start: Vector3, -- flat (Y 0)
	diveAt: number,
	t: number, -- the ball sample the box meets
	ball: Vector3,
	into: number, -- u: s into the lunge at that sample
	cost: number,
}
BotBrain.DIVE_DIRS = 16
BotBrain.DIVE_STEP = 1 / 120
function BotBrain.diveOptions(
	w: World,
	b: BotView,
	traj: Trajectory.Trajectory,
	untilT: number,
	from: number?, -- R-069 fix 2 (A-062): the earliest dive start (the backup's decision time); nil = now
	ballFrom: number?, -- T-204: sample the ball only after this time (a lane path's contact, traj.t0); nil = the old grid
	anyOnly: boolean? -- T-204: return at the first valid option (the audits ask only "is there a dive"); nil = the full search
): { [number]: DiveOption }
	local earliest = math.max(w.now, from or w.now)
	local best: { [number]: DiveOption } = {}
	local margin = BotBrain.WINDOW_MARGIN
	local sphere = Tune.get("Dive.Shape") >= 0.5
	local radius = Tune.get("Dive.Radius")
	local ballR = Config.Ball.Diameter / 2
	local halfL = Tune.get("Dive.BoxSize.Length") / 2 - margin
	local halfW = Tune.get("Dive.BoxSize.Width") / 2 - margin
	local halfH = if sphere then radius else Tune.get("Dive.BoxSize.Height") / 2
	local boxY = BotBrain.diveY() - Tune.get("Dive.BoxDown")
	local top, bottom = boxY + halfH + ballR - margin, boxY - halfH - ballR + margin
	local fwd, side = Tune.get("Dive.BoxForward"), Tune.get("Dive.BoxSide")
	local dur = Tune.get("Dive.Duration")
	local frames = math.max(1, math.ceil(dur * 60 - 1e-9))
	local floorY = BallSim.floorContactY()
	local hl, hw = Court.halfLength() + 8, Court.halfWidth() + 8
	local clear = BotBrain.NET_CLEAR
	local penalty = Config.Bot.DivePenalty
	local nDirs = BotBrain.DIVE_DIRS
	local dirs: { Vector3 } = {}
	for k = 0, nDirs - 1 do
		local a = 2 * math.pi * k / nDirs
		dirs[k + 1] = Vector3.new(math.cos(a), 0, math.sin(a))
	end
	local q = flat(b.pos)
	local t = earliest
	for _ = 1, 1200 do
		t += BotBrain.DIVE_STEP
		if t >= untilT then
			break
		end
		if ballFrom and t < ballFrom then
			continue -- T-204: before the path's contact the ball isn't on it (the backward extrapolation can dip below the floor)
		end
		local p = Trajectory.positionAt(traj, t)
		if p.Y < floorY then
			break
		end
		local rho = 0
		if sphere then
			local r = radius + ballR - margin
			local dy = p.Y - boxY
			rho = if r > math.abs(dy) then math.sqrt(r * r - dy * dy) else -1
		end
		if
			p.Y <= top
			and p.Y >= bottom
			and rho >= 0
			and BotBrain.netPlayable(p, b.side)
			and math.abs(p.X) <= hl
			and math.abs(p.Z) <= hw
		then
			local pf = flat(p)
			dirs[nDirs + 1] = TouchMath.flatUnit(pf - q) :: any
			for slot = 1, nDirs + 1 do
				local d = dirs[slot]
				if d then
					local r = d:Cross(Vector3.yAxis)
					for i = 1, frames do
						local u = dur * i / frames
						local lunge = DiveMath.lungeOffset(u)
						-- the start whose box at u is centred on the ball, then moved toward the bot inside the box
						local c0 = pf - d * (lunge + fwd) - r * side
						local v = c0 - q
						local start
						if sphere then
							local m = v.Magnitude
							start = if m > rho then c0 - v * (rho / m) else q
						else
							local a = math.clamp(v:Dot(d), -halfL, halfL)
							local l = math.clamp(v:Dot(r), -halfW, halfW)
							start = c0 - d * a - r * l
						end
						local at = start + d * lunge
						local diveAt = t - u
						if
							diveAt > earliest
							and math.abs(start.X) <= hl
							and math.abs(start.Z) <= hw
							and start.X * b.side >= clear
							and at.X * b.side >= clear
						then
							local cost = arrival(w, b, start) + penalty
							local old = best[slot]
							if
								(old == nil or cost < old.cost - 1e-9)
								and reachW(w, b, Vector3.new(start.X, BotBrain.STANDING_Y, start.Z), diveAt)
							then
								best[slot] = {
									slot = slot,
									dir = d,
									start = start,
									diveAt = diveAt,
									t = t,
									ball = p,
									into = u,
									cost = cost,
								}
								if anyOnly then
									return best
								end
							end
						end
					end
				end
			end
		end
	end
	return best
end

-- R-063 fix 3: the cheapest of BotBrain.diveOptions (ties: the lower slot), or nil.
function BotBrain.bestDive(options: { [number]: DiveOption }): DiveOption?
	local pick: DiveOption? = nil
	for slot = 1, BotBrain.DIVE_DIRS + 1 do
		local o = options[slot]
		if o and (pick == nil or o.cost < pick.cost - 1e-9) then
			pick = o
		end
	end
	return pick
end

-- R-063 fix 3: the searched dive as a task (diveTask's shape: run to the start by the press, face the dive, press
-- with the difficulty's frame noise), and the option it came from (its cost). nil = no dive makes it.
function BotBrain.diveSearch(
	w: World,
	b: BotView,
	traj: Trajectory.Trajectory,
	untilT: number,
	ballFrom: number? -- T-231: diveOptions' `ballFrom` (the lane pre-dive's path contact); nil = the old grid
): (Task?, DiveOption?)
	local o = BotBrain.bestDive(BotBrain.diveOptions(w, b, traj, untilT, nil, ballFrom))
	if not o then
		return nil, nil
	end
	return {
		kind = "dive",
		goal = Vector3.new(o.start.X, BotBrain.STANDING_Y, o.start.Z),
		goalAt = o.diveAt,
		facing = o.dir,
		diveAt = o.diveAt + noise(w),
		diveDir = o.dir,
	},
		o
end

-- R-063 fix 3: a searched dive's bid in the call: the old dive bid's cost (s to the press + Bot.DivePenalty, and the
-- same number as its deadline: the search already checked the start is reachable). The option's own `cost` (arrival
-- at the start + DivePenalty) only picks among dives; as a bid it undercut the other bots' running receives (a dive
-- from where the bot stands costs ~ the reaction), so dives replaced good passes: first sweep, side-out -8.5 pts
-- [-11.2, -5.9], pass quality 0.833 -> 0.591 (STATUS-B R-063 fix 3).
function BotBrain.diveBidCost(o: DiveOption, now: number): number
	return o.diveAt - now + Config.Bot.DivePenalty
end

-- R-063 fix 3: Bot.DiveSearch's mode: 0 = diveTask (+ windowDive) only; 1 = the search replaces them where a bot has
-- no receive (the touch-1 / dig call and the lane pre-dive); 2 = 1, and a bot with a receive also bids its cheapest
-- dive (the call takes whichever of the two costs less).
function BotBrain.diveSearchMode(): number
	local v = Tune.get("Bot.DiveSearch")
	return if v >= 1.5 then 2 elseif v >= 0.5 then 1 else 0
end

-- T-204: the reach audits' dive half (auditReadCells / defenceCoverage; nothing in play reads it): can `b` dive the
-- ball on `traj` before `untilT`? With the search on (diveSearchMode() >= 1) a cell counts only if the search finds a
-- dive (BotBrain.diveOptions, the pure half of diveSearch: no press-noise rng draw; stopped at the first valid option,
-- the same yes / no); mode 0 keeps diveTask's one geometry (diveStart). The search samples the ball only from the lane
-- path's contact (traj.t0) on: from `now` (the take-off) it would read the spike extrapolated back before the hit, and
-- a backward point under the floor ends its scan with no dive at all (Q-167 (2): play's preDive still samples from now).
-- The KILLED board path's gates (blockBoard / intentDefence) still ask diveStart directly: this helper doesn't serve them.
BotBrain._auditDiveInvertForTests = false -- T-204 mutant (tests only): the mode check inverted
function BotBrain.auditDiveReach(w: World, b: BotView, traj: Trajectory.Trajectory, untilT: number): boolean
	if (BotBrain.diveSearchMode() >= 1) ~= BotBrain._auditDiveInvertForTests then
		return next(BotBrain.diveOptions(w, b, traj, untilT, nil, traj.t0, true)) ~= nil
	end
	return diveStart(w, b, traj, untilT) ~= nil
end

local interceptFor: (
	w: World,
	b: BotView,
	traj: Trajectory.Trajectory,
	untilT: number,
	side: number,
	target: Vector3,
	tR: number?,
	pR: Vector3?
) -> Intercept?
local backup: (
	World,
	{ BotView },
	{ BotTeam.Bid },
	{ [number]: Task },
	number,
	number,
	Task,
	Vector3,
	{ [number]: Task },
	boolean,
	(BotView) -> boolean
) -> ()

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

-- Targets (T-083) --------------------------------------------------------------------------------------------------

-- The defenders of `team` as the target scorer sees them: a bot in the air or busy (diving / charging) starts late.
function BotBrain.defenders(bots: { BotView }, team: string, reaction: number): { BotTeam.Defender }
	local out = {}
	for _, b in bots do
		if b.team == team then
			local late = if b.airborne then 0.5 elseif b.busy then 0.4 else 0
			table.insert(out, { pos = b.pos, speed = speedOf(b), delay = reaction + late })
		end
	end
	return out
end

export type Target = { cell: Vector3, traj: Trajectory.Trajectory, flight: number, margin: number }

-- Every reachable target cell of a spike from `contact` (hitter on `side`, launch `speedPower` x MaxSpeed), best
-- first by BotTeam.pathMargin (a coverage map without the freeze: can a defender get under the path in time).
function BotBrain.targets(
	contact: Vector3,
	speedPower: number,
	side: number,
	defenders: { BotTeam.Defender },
	t0: number?
): { Target }
	local out: { Target } = {}
	for _, cell in BotTeam.targetCells(side) do
		local traj, _, flight = TouchMath.buildSpikeTo(contact, cell, speedPower, side, t0)
		if traj and flight then
			table.insert(out, {
				cell = cell,
				traj = traj,
				flight = flight,
				margin = BotTeam.pathMargin(traj, flight, defenders),
			})
		end
	end
	table.sort(out, BotBrain.targetBefore)
	return out
end

-- BotBrain.targets' order: margin high first, then cell X, then cell Z (a total order on distinct cells).
function BotBrain.targetBefore(a: Target, b: Target): boolean
	if a.margin ~= b.margin then
		return a.margin > b.margin
	end
	if a.cell.X ~= b.cell.X then
		return a.cell.X < b.cell.X
	end
	return a.cell.Z < b.cell.Z
end

-- R-176: true when the path to `cell` can't have a margin of `need` or more, judged without building it.
-- pathMargin's last sample is the landing (within float error of the cell), where a defender's need is at most its
-- standing need at the cell plus LAND_SLACK studs of travel, and the ball time there is the flight, at least the flat
-- distance over the launch speed `speed` (drag only slows it; FLIGHT_SHARE covers the solve's tolerance). If that
-- bound is below `need` for some defender, the path's margin is too.
local LAND_SLACK, FLIGHT_SHARE = 0.5, 0.9
local function landingBelow(
	contact: Vector3,
	cell: Vector3,
	speed: number,
	standReach: number,
	defenders: { BotTeam.Defender },
	need: number
): boolean
	local fx, fz = cell.X - contact.X, cell.Z - contact.Z
	local flightAtLeast = FLIGHT_SHARE * math.sqrt(fx * fx + fz * fz) / speed
	for _, d in defenders do
		local dx, dz = d.pos.X - cell.X, d.pos.Z - cell.Z
		local dist = math.sqrt(dx * dx + dz * dz) + LAND_SLACK
		if d.delay + math.max(dist - standReach, 0) / d.speed - flightAtLeast < need then
			return true
		end
	end
	return false
end

-- R-176: whether BotBrain.targets(contact, speedPower, side, defenders, t0) would list a cell whose margin is at least
-- `need` (its first, best margin >= need), without building or sorting the list: the cells stop at the first that
-- is, and each path's scan stops once it is below `need`. The Stillpoint choice asks only this. A cell whose path
-- can't reach `need` (landingBelow) is skipped before its path is built.
function BotBrain.anyOpenCell(
	contact: Vector3,
	speedPower: number,
	side: number,
	defenders: { BotTeam.Defender },
	need: number,
	t0: number?
): boolean
	local speed = BallSim.ballSpeed(Tune.get("Spike.MaxSpeed")) * speedPower -- buildSpikeTo's launch speed (T-140: ball time)
	local standReach = BotTeam.reach()
	for _, cell in BotTeam.targetCells(side) do
		if not landingBelow(contact, cell, speed, standReach, defenders, need) then
			local traj, _, flight = TouchMath.buildSpikeTo(contact, cell, speedPower, side, t0)
			if traj and flight and BotTeam.pathMargin(traj, flight, defenders, nil, need) >= need then
				return true
			end
		end
	end
	return false
end

-- T-139 suspect 3: exactly the first `k` entries of BotBrain.targets(contact, speedPower, side, defenders, t0) (the
-- same cells, paths, flights and margins, in the same order), without building and scoring every cell. Once k cells
-- are kept, `floor` = the k-th best margin kept so far (it only rises, and the final k-th margin is at least it):
-- a cell whose margin is below `floor` can't be in the first k (the order is margin first), so it is skipped
-- before its path is built when landingBelow says so, and otherwise its pathMargin scan stops once below `floor`
-- (a scan that doesn't stop returns the exact margin). Cells at exactly `floor` are kept, so ties by cell X / Z
-- resolve as in targets. attackAim draws from the first Config.Bot.AimTop.
function BotBrain.topTargets(
	contact: Vector3,
	speedPower: number,
	side: number,
	defenders: { BotTeam.Defender },
	k: number,
	t0: number?
): { Target }
	local out: { Target } = {}
	if k < 1 then
		return out
	end
	local speed = BallSim.ballSpeed(Tune.get("Spike.MaxSpeed")) * speedPower -- buildSpikeTo's launch speed (T-140: ball time)
	local standReach = BotTeam.reach()
	local best: { number } = table.create(k + 1) -- the k largest margins kept so far, high first
	for _, cell in BotTeam.targetCells(side) do
		local floor: number? = if #best >= k then best[k] else nil
		if not (floor and landingBelow(contact, cell, speed, standReach, defenders, floor)) then
			local traj, _, flight = TouchMath.buildSpikeTo(contact, cell, speedPower, side, t0)
			if traj and flight then
				local margin = BotTeam.pathMargin(traj, flight, defenders, nil, floor)
				if not floor or margin >= floor then
					table.insert(out, { cell = cell, traj = traj, flight = flight, margin = margin })
					local at = #best + 1
					while at > 1 and best[at - 1] < margin do
						at -= 1
					end
					table.insert(best, at, margin)
					if #best > k then
						best[k + 1] = nil
					end
				end
			end
		end
	end
	table.sort(out, BotBrain.targetBefore)
	for i = #out, k + 1, -1 do
		out[i] = nil
	end
	return out
end

-- T-083 attack / jump-serve aim: the best open cell (skipping the first few whose path `covered` says a box would
-- touch, e.g. a jumping block), plus the difficulty's yaw error. Falls back to spikeAim when no cell is reachable.
-- Returns (aim, target cell, margin, yaw error).
function BotBrain.attackAim(
	r: Rng,
	d: number,
	contact: Vector3,
	speedPower: number,
	side: number,
	facing: Vector3,
	defenders: { BotTeam.Defender },
	covered: ((Trajectory.Trajectory, number, Vector3) -> boolean)? -- (path, flight, target cell)
): (Vector3, Vector3?, number?, number)
	-- T-090 spec 5: draw among the AimTop most open cells with p ~ exp(margin / Bot.AimTemperature), so a defence running
	-- the same lane analysis can't read it perfectly (temperature -> 0 = the old argmax). Covered cells are rejected as
	-- they are drawn (the draw repeats over the rest): the same odds as drawing among the uncovered ones, and the
	-- (expensive) path check runs only on drawn cells. T-139 suspect 3: topTargets = targets' first AimTop, cheaper.
	local pool: { Target } = BotBrain.topTargets(contact, speedPower, side, defenders, Config.Bot.AimTop)
	local temp = Tune.get("Bot.AimTemperature")
	while #pool > 0 do
		local margins = {}
		for i, t in pool do
			margins[i] = t.margin
		end
		local i = BotBrain.draw(r, BotTeam.softmax(margins, temp))
		local t = pool[i]
		if not covered or not covered(t.traj, t.flight, t.cell) then
			local yaw = BotBrain.range(r, -1.5, 1.5) * (1 - math.clamp(d, 0, 1))
			return TouchMath.rotateYaw(t.traj.v0.Unit, yaw), t.cell, t.margin, yaw
		end
		table.remove(pool, i)
	end
	local aim, target = BotBrain.spikeAim(r, contact, speedPower, side, facing)
	return aim, target, nil, 0
end

-- A-054 (T-090 part 8): how long before the planned contact a hitter at difficulty `d` commits its aim (s):
-- Bot.AimCommit, plus Bot.AimCommitPerLevel x (1 - d) (lower difficulty commits earlier). `override` (MatchSim
-- Options.aimCommit) replaces Bot.AimCommit; <= 0 = no commit (the aim is chosen at the contact, as before A-054).
function BotBrain.aimCommitLead(d: number, override: number?): number
	local base = if override ~= nil then override else Tune.get("Bot.AimCommit")
	if base <= 0 then
		return 0
	end
	return base + (1 - math.clamp(d, 0, 1)) * Tune.get("Bot.AimCommitPerLevel")
end

-- A-054: is it time to commit the aim of attack `task` at game time `now` (lead from aimCommitLead)? Once per task,
-- not for a Stillpoint attack (its aim is the map pick) or a jump serve (no block to read; aims at the contact).
function BotBrain.aimCommitDue(task: Task?, now: number, lead: number): boolean
	if not task or task.kind ~= "attack" or task.stillpoint or task.aimCommit or not task.contactAt then
		return false
	end
	return lead > 0 and now >= task.contactAt - lead
end

-- T-173 (Bot.AimTurn): an attacking bot's body turns from its task facing `base` toward its committed aim, so a human
-- blocker has a body to read. The yaw is the signed flat angle from base to the commit's aim, clamped to
-- +-Bot.AimTurnMaxDeg, reached at Bot.AimTurnRate deg/s from commit.at: a function of game time g, never of frames
-- (class F). No commit / g before the commit / no flat aim (zero or NaN) / flag 0 -> base itself. The planner is not
-- told (the commit is AimCommit s out); the ball, the aim and the hitbox radius never change.
-- Test-only mutants (tests/AimTurn): "frames" = the turn counts calls (frames at 60 fps) instead of seconds;
-- "noclamp" = no +-AimTurnMaxDeg clamp. nil in the game.
BotBrain._aimTurnMutantForTests = nil :: string?

function BotBrain.aimTurnFacing(base: Vector3, commit: AimCommit?, g: number): Vector3
	if commit == nil or Tune.get("Bot.AimTurn") == 0 or g <= commit.at then
		return base
	end
	local b = TouchMath.flatUnit(base)
	local a = TouchMath.flatUnit(commit.aim)
	if b == nil or a == nil or a.X ~= a.X or a.Z ~= a.Z then
		return base
	end
	local target = math.deg(math.atan2(b:Cross(a).Y, b:Dot(a))) -- TouchMath.rotateYaw's sign: + = +X toward -Z
	local maxDeg = Tune.get("Bot.AimTurnMaxDeg")
	local mutant = BotBrain._aimTurnMutantForTests
	if mutant ~= "noclamp" then
		target = math.clamp(target, -maxDeg, maxDeg)
	end
	local elapsed = g - commit.at
	if mutant == "frames" then
		local c = commit :: any
		c.mutantFrames = (c.mutantFrames or 0) + 1
		elapsed = c.mutantFrames / 60
	end
	local yaw = math.min(math.abs(target), Tune.get("Bot.AimTurnRate") * elapsed)
	if yaw <= 0 then
		return base
	end
	return TouchMath.rotateYaw(b, if target < 0 then -yaw else yaw)
end

-- A-054: a grounded opponent at the net, as a hitter projects its block at the contact: its full standing jump at the
-- block spot (X = side x 1.5, BotBrain.blockPlanWindow's spot; its own Z), root at the jump's peak. The defence times
-- its jump so the box peaks as the spike crosses, so the peak box is the block the hitter has to beat.
function BotBrain.projectedBlockRoot(pos: Vector3, side: number): Vector3
	local vy = BotBrain.launchVy(1, false)
	local hw = Court.halfWidth() - 1
	return Vector3.new(
		side * 1.5,
		BotBrain.STANDING_Y + BotBrain.rise(vy, BotBrain.apexTime(vy)),
		math.clamp(pos.Z, -hw, hw)
	)
end

-- A-054: an opponent as the hitter projects it to its contact (a Types.FreezeDefender-shaped entry already at the
-- contact time): grounded at the net (TouchMath.blockInNetRange) -> its full block jump (projectedBlockRoot), airborne
-- with the block box on, no motion. Any other entry is returned as is. `side` = the defending court's X sign.
function BotBrain.projectGrounded(e: { [string]: any }, side: number): { [string]: any }
	if e.airborne or not TouchMath.blockInNetRange(e.pos) then
		return e
	end
	local out = table.clone(e)
	out.pos = BotBrain.projectedBlockRoot(e.pos, side)
	out.vel = Vector3.zero
	out.airborne = true
	out.block = true
	return out
end

-- A-054: an entry seen at its own time, `ahead` s before the contact, carried to the contact: airborne -> along its
-- floated jump from pos / vel (JumpMath.rootAt, landing at standY; velocity by a central difference), its block box
-- kept only while still airborne and in net range; landed by then -> grounded at the landing spot (not projected:
-- it can't jump again in time). A grounded entry -> projectGrounded. (BotService's players; bots use their arcs.)
function BotBrain.projectSeen(
	e: { [string]: any },
	ahead: number,
	side: number,
	gravity: { g: number, w: number, c: number }
): { [string]: any }
	local out = table.clone(e)
	local vel = e.vel :: Vector3
	if e.airborne and vel.Magnitude > 1e-3 and ahead > 0 then
		local standY = if type(e.standY) == "number" then e.standY else BotBrain.STANDING_Y
		local function at(dt: number): Vector3
			return JumpMath.rootAt(e.pos, vel, dt, gravity.g, gravity.w, gravity.c, standY)
		end
		local pos = at(ahead)
		if pos.Y <= standY + 1e-6 then
			out.pos = Vector3.new(pos.X, standY, pos.Z)
			out.vel = Vector3.zero
			out.airborne = false
			out.block = false
			return out
		else
			local h = 1e-3
			out.pos = pos
			out.vel = (at(ahead + h) - at(math.max(ahead - h, 0))) / (ahead + h - math.max(ahead - h, 0))
			out.block = e.block == true and TouchMath.blockInNetRange(pos)
		end
	end
	return BotBrain.projectGrounded(out, side)
end

-- A-054: the hitter's other possible contacts around its planned contact `tc` on the set `traj`: the press fires on
-- the first frame at / after tc and the ball enters the hand box somewhere inside that frame, so the real contact
-- lies in [tc - dt, tc]. Returns the contact times tc - dt and tc - dt / 2 (not before `now` or the set's start);
-- tc itself is the path attackAim already builds.
function BotBrain.commitContactTimes(
	traj: Trajectory.Trajectory,
	tc: number,
	dt: number,
	now: number
): { number }
	local out = {}
	for _, back in { dt, dt / 2 } do
		local t = tc - back
		if t >= now and t >= traj.t0 then
			table.insert(out, t)
		end
	end
	return out
end

-- One extra contact of the commit's check: the contact point, its time, and the projected view at that time.
export type CommitContact = { p: Vector3, t: number, prepared: { StillpointMath.DefenderBoxes } }

-- A-054: the commit's block check: is the path `path` (flight `flight`, to `cell`) touched by a block box of
-- `prepared` (the projected view at its contact), or the path to the same cell from any of `contacts` by the boxes of
-- that contact's own view? Exact boxes, no margin; a contact the cell is out of reach from is skipped.
function BotBrain.pathsCovered(
	path: Trajectory.Trajectory,
	flight: number,
	cell: Vector3,
	contacts: { CommitContact },
	speedPower: number,
	side: number,
	prepared: { StillpointMath.DefenderBoxes }
): boolean
	local segments = Config.Techniques.Stillpoint.PathSegments
	if StillpointMath.pathCoveredByPrepared(path, prepared, segments, flight) == "block" then
		return true
	end
	for _, c in contacts do
		local other, _, f = TouchMath.buildSpikeTo(c.p, cell, speedPower, side, c.t)
		if
			other
			and f
			and StillpointMath.pathCoveredByPrepared(other, c.prepared, segments, f) == "block"
		then
			return true
		end
	end
	return false
end

-- A-054: the spike direction at the real contact for a committed aim: the path from `contact` to the committed cell
-- (TouchMath.buildSpikeTo at the real launch speed) turned by the committed yaw error; the committed `aim` when there
-- is no cell or the cell is out of reach from this contact. The aim never re-reads the defence.
function BotBrain.committedAim(c: AimCommit, contact: Vector3, speedPower: number, side: number): Vector3
	local cell = c.cell
	if cell then
		local traj = TouchMath.buildSpikeTo(contact, cell, speedPower, side)
		if traj then
			return TouchMath.rotateYaw(traj.v0.Unit, c.yaw)
		end
	end
	return c.aim
end

-- T-090: an index drawn from probabilities `ps` (summing to 1). A single certain entry draws no random number.
function BotBrain.draw(r: Rng, ps: { number }): number
	for i, p in ps do
		if p >= 1 - 1e-12 then
			return i
		end
	end
	local u = BotBrain.next(r)
	local acc = 0
	for i, p in ps do
		acc += p
		if u < acc then
			return i
		end
	end
	return #ps
end

-- Block (T-083) ------------------------------------------------------------------------------------------------------

-- A-171 (a): `hi` / `hiAt` = the window's highest net crossing inside the box's Z span (BotBrain.blockHalfSpan around
-- `cross`) and its time; read only by Bot.BlockWipeAware's top check (BotBrain.blockClean). One spike = `cross`.
export type BlockPlan = {
	jumpAt: number,
	charge: number,
	spot: Vector3,
	crossAt: number,
	cross: Vector3,
	hi: Vector3?,
	hiAt: number?,
}

-- R-053: a bot's block fire rule, the same as ActionController.stepBlock: one fire per box entry (the latch holds
-- while the ball stays in the box and is released when it leaves), only for a ball coming into the blocker's own
-- court (TouchMath.blockIncoming at the entry time), and never on the bot's own live Block (its deflection is still
-- inside the box for a frame or two). `inBox` = the block box is active and this frame's move touches it.
-- Returns (fire, latched after this frame).
function BotBrain.blockFire(
	latched: boolean,
	inBox: boolean,
	incoming: boolean,
	ownBlock: boolean
): (boolean, boolean)
	if not inBox then
		return false, false
	end
	if latched then
		return false, true
	end
	return incoming and not ownBlock, true
end

-- Block on a predicted spike path: the box (standing jump) peaks when the ball crosses the net plane, at the charge
-- whose peak puts the box centre at the crossing height (clamped 0..1). The root stands 1.5 studs off the net
-- (`side` = the blocker's court) in line with the crossing.
function BotBrain.blockPlan(spike: Trajectory.Trajectory, side: number): BlockPlan?
	return BotBrain.blockPlanWindow({ spike }, side)
end

-- T-090 part 7 (A-050): one block for a window of predicted spikes (the hitter's reachable contacts and depths): the
-- box peaks at the middle of their net-crossing times, its centre at the middle of their crossing heights and Z span,
-- so the edges of the box are as far as possible from every spike in the window. One spike = blockPlan. nil when none
-- crosses the net.
function BotBrain.blockPlanWindow(spikes: { Trajectory.Trajectory }, side: number): BlockPlan?
	local tLo, tHi = math.huge, -math.huge
	local zLo, zHi = math.huge, -math.huge
	local yLo, yHi = math.huge, -math.huge
	local n = 0
	local crossings: { { t: number, p: Vector3 } } = {}
	for _, spike in spikes do
		local tX = Trajectory.planeCrossTime(spike, "X", 0)
		if tX then
			local c = Trajectory.positionAt(spike, tX)
			tLo, tHi = math.min(tLo, tX), math.max(tHi, tX)
			zLo, zHi = math.min(zLo, c.Z), math.max(zHi, c.Z)
			yLo, yHi = math.min(yLo, c.Y), math.max(yHi, c.Y)
			n += 1
			crossings[n] = { t = tX, p = c }
		end
	end
	if n == 0 then
		return nil
	end
	local tX = (tLo + tHi) / 2
	local c = Vector3.new(0, (yLo + yHi) / 2, (zLo + zHi) / 2)
	-- A-171 (a): the highest crossing the box's Z span meets, never below the middle one (the old check's point; ties
	-- keep the earlier crossing)
	local half = BotBrain.blockHalfSpan()
	local hiC, hiAt = c, tX
	for _, x in crossings do
		if math.abs(x.p.Z - c.Z) <= half and x.p.Y > hiC.Y + 1e-9 then
			hiC, hiAt = x.p, x.t
		end
	end
	local need = c.Y - BotBrain.STANDING_Y - Tune.get("Block.BoxUp")
	local function peak(charge: number): number
		local vy = BotBrain.launchVy(charge, false)
		return BotBrain.rise(vy, BotBrain.apexTime(vy))
	end
	local charge = 0
	if need >= peak(1) then
		charge = 1
	elseif need > peak(0) then
		local lo, hi = 0, 1
		for _ = 1, 30 do
			local m = (lo + hi) / 2
			if peak(m) < need then
				lo = m
			else
				hi = m
			end
		end
		charge = hi
	end
	local vy0 = BotBrain.launchVy(charge, false)
	local hw = Court.halfWidth() - 1
	return {
		jumpAt = tX - BotBrain.apexTime(vy0),
		charge = charge,
		spot = Vector3.new(side * 1.5, BotBrain.STANDING_Y, math.clamp(c.Z, -hw, hw)),
		crossAt = tX,
		cross = c,
		hi = hiC,
		hiAt = hiAt,
	}
end

-- R-075 (A-059): the defence's read of an opponent's attack on this set, from visible state only: the set's path and
-- the hitter's position / facing. Never the hitter's planner, grid phase, charge, contactAt or aim commit, so changing
-- any of those leaves the read (and every defence plan built on it) unchanged. The predicted speed is the one the read's
-- assumed jump would give.
export type PredictedAttack = {
	hitter: BotView,
	tc: number, -- the read's contact time (the centre of its window)
	kind: string, -- R-093: the read's take-off, "run" or "stand"
	spread: number, -- s: the read's tc window is tc +- this (BotBrain.readSpread)
	contact: Vector3,
	speedPower: number,
	spike: Trajectory.Trajectory?, -- the straight spike to mid-depth (the block's read)
	window: { Trajectory.Trajectory }, -- the same spike from every contact time of the read's window
}

-- T-090 part 7 (A-050): the hitter's reachable contact window, as the block reads it: contacts at tc +- `span`
-- (default Config.Bot.BlockWindow; R-075: the read's spread) Bot.BlockWindowStep apart along the set `traj`, inside
-- (now, untilT), and from each a straight spike (the hitter on `hitterSide`, `speedPower`) to every
-- Bot.BlockReadDepths depth, short to deep (their net crossings span more height than the box).
-- A-165 (Bot.DirectionRead): `cells` (BotBrain.directionCells) = the read's aim points; each contact's spikes go to
-- those instead of straight ahead. nil = straight (the old window).
function BotBrain.blockWindow(
	traj: Trajectory.Trajectory,
	tc: number,
	speedPower: number,
	hitterSide: number,
	now: number,
	untilT: number,
	span: number?,
	cells: { Vector3 }?
): { Trajectory.Trajectory }
	local window: { Trajectory.Trajectory } = {}
	local hw = Court.halfWidth() - 2
	local wstep = Config.Bot.BlockWindowStep
	local k = math.floor((span or Config.Bot.BlockWindow) / wstep + 1e-6)
	for i = -k, k do
		local t = tc + i * wstep
		if t > now and t < untilT then
			local p = Trajectory.positionAt(traj, t)
			if cells then
				for _, cell in cells do
					local path = TouchMath.buildSpikeTo(p, cell, speedPower, hitterSide, t)
					if path then
						table.insert(window, path)
					end
				end
			else
				for _, depth in Config.Bot.BlockReadDepths do
					local target = Vector3.new(-hitterSide * depth, 0, math.clamp(p.Z, -hw, hw))
					local path = TouchMath.buildSpikeTo(p, target, speedPower, hitterSide, t)
					if path then
						table.insert(window, path)
					end
				end
			end
		end
	end
	return window
end

-- A-165 (Q-120): Bot.DirectionRead is on.
function BotBrain.directionReadOn(): boolean
	return Tune.get("Bot.DirectionRead") >= 0.5
end

BotBrain._directionStraightForTests = false -- A-165 mutation: true = directionCells gives nil (the straight window)

-- A-165 (Q-120, Bot.DirectionRead 1): where the block reads the spike going, from visible state only (the hitter's
-- facing and the defending team's own positions; never the hitter's aim draw, aim commit, plan or rng). Two cues:
--   * facing (option 1): a hitter whose flat facing is off its net normal by more than Bot.DirectionFacingDeg (a human
--     with shift lock faces its aim) spikes along it: one cell per Bot.BlockReadDepths depth on that line from
--     `contact`, kept in the court (Court.halfWidth() - 2);
--   * the defence's own lane read (option 3): else the Config.Bot.DirectionTop most open cells of a spike from
--     `contact` (BotBrain.topTargets on `team`'s visible defenders, the same scorer the hitter's attackAim draws from).
-- Returns nil at flag 0 (blockWindow's straight window) or when neither cue gives a cell.
function BotBrain.directionCells(
	w: World,
	team: string,
	hitter: BotView,
	contact: Vector3,
	speedPower: number,
	tc: number
): { Vector3 }?
	if not BotBrain.directionReadOn() or BotBrain._directionStraightForTests then
		return nil
	end
	local hitterSide = hitter.side
	local n = BotBrain.netFacing(hitterSide)
	local f = TouchMath.flatUnit(hitter.facing)
	local hw = Court.halfWidth() - 2
	if f and f:Dot(n) > 0.2 and f:Dot(n) < math.cos(math.rad(Tune.get("Bot.DirectionFacingDeg"))) then
		local cells: { Vector3 } = {}
		for _, depth in Config.Bot.BlockReadDepths do
			local x = -hitterSide * depth
			local s = (x - contact.X) / f.X
			table.insert(cells, Vector3.new(x, 0, math.clamp(contact.Z + f.Z * s, -hw, hw)))
		end
		return cells
	end
	local defenders = BotBrain.defenders(w.bots, team, reactionOf(w))
	local top = BotBrain.topTargets(contact, speedPower, hitterSide, defenders, Config.Bot.DirectionTop, tc)
	if #top == 0 then
		return nil
	end
	local cells: { Vector3 } = table.create(#top)
	for i, tg in top do
		cells[i] = tg.cell
	end
	return cells
end

-- Q-117 (test only): the take-off read's block window. With a time-only read shift (placeAt ~= tc) the window is
-- anchored on the set at placeAt and every path starts (tc - placeAt) s later, so only its times move. Else blockWindow.
function BotBrain.readWindow(
	traj: Trajectory.Trajectory,
	tc: number,
	placeAt: number?,
	speedPower: number,
	hitterSide: number,
	now: number,
	untilT: number,
	span: number,
	cells: { Vector3 }?
): { Trajectory.Trajectory }
	if placeAt == nil or placeAt == tc then
		return BotBrain.blockWindow(traj, tc, speedPower, hitterSide, now, untilT, span, cells)
	end
	local window = BotBrain.blockWindow(traj, placeAt, speedPower, hitterSide, now, untilT, span, cells)
	for i, path in window do
		local moved = table.clone(path)
		moved.t0 += tc - placeAt
		window[i] = moved
	end
	return window
end

-- R-075: half-width (s) of the read's contact-time window at difficulty `d`: Bot.ReadSpreadTc x (1 - d) on top of
-- Bot.ReadSpreadFloor (even a max-level reader can't see the hitter's timing to the frame).
function BotBrain.readSpread(d: number): number
	return Config.Bot.ReadSpreadFloor + Tune.get("Bot.ReadSpreadTc") * (1 - math.clamp(d, 0, 1))
end

BotBrain.READ_STEP = 1 / 60 -- R-075: the read's own contact-time scan (from `now`; never the hitter's planAttack grid)

-- R-075: where and when a grounded opponent `o` would meet the set `traj`, as a reader sees it: the reader assumes a
-- standing jump of Bot.ReadCharge met at its apex (hand at Spike.HandUp above the apex root). The contact is the first
-- READ_STEP time after `now` + the reaction at which the set is at most Bot.ReadBand above that hand height, the hitter's
-- take-off root (the ball's flat point minus facing x Spike.HandForward) is on its own side and in the court, and the
-- hitter can walk there before the assumed charge starts. Returns (tc, contact, speedPower, kind) or nil; kind is
-- "run" or "stand".
-- T-104 part 1 (R-077 item 3, Bot.ReadRun): hitters run in when they have the room and the time, so at each step
-- the reader also tries the same charge as a running take-off (the running apex, part 0's carry along `facing`, a
-- BotBrain.RUNUP sprint before it, the landing short of the net) from where the hitter visibly is.
-- R-093 (Bot.ReadRunGate 1): the hitter doesn't take the earliest running contact any more (A-077 item 1): it runs
-- only when BotBrain.runBeatsStandQ passes. So the reader finds the first running and the first standing contact and
-- picks between them with that same gate. Each side's spike quality is the one the hitter's planner gets at that
-- contact (BotBrain.planQuality: planAttack's own pick there, not the read's apex). A standing contact
-- that comes first is read as today (a later running one is lower). No Bot.RunRetryFull candidate: a full-charge
-- running contact after a weak first one needs the ball higher later, and on 3390 sampled sets (descending and
-- rising) it never changed a read. Gate 0 = the earliest of the two (T-104 part 1). Only the hitter's position goes
-- in (the R-075 invariance row still holds).
-- R-109 (Bot.RunKindVisible 1): the run / stand pick is the hitter's own (BotBrain.attackKind: its choice on the
-- canonical grid from its visible view), not the gate on the read's two contacts. The read's contact of that kind is
-- used; when its scan found only the other kind, the canonical plan's contact. No contact in the scan = no read (as
-- before). The scan is split from the pick (readScan / readPick) so predictedAttack can skip attackKind for an
-- opponent whose earliest possible read can't beat the best read so far.
type ReadScan = {
	tRun: number?,
	pRun: Vector3?,
	tStand: number?,
	pStand: Vector3?,
	powRun: number,
	powStand: number,
}

local function kindVisible(): boolean
	return Tune.get("Bot.ReadRun") >= 0.5
		and Tune.get("Bot.ReadRunGate") >= 0.5
		and Tune.get("Bot.RunKindVisible") >= 0.5
		and Tune.get("Bot.RunAttack") >= 0.5
end

-- A-254: the charges the timed read tries, most first (attackAt's CHARGES, reversed).
local READ_CHARGES: { number } = { 1, 0.5, 0 }

-- A-254 (Bot.ReadTiming): the reader takes the hitter's charge from its visible timing (BotBrain.readContact).
function BotBrain.readTimingOn(): boolean
	return Tune.get("Bot.ReadTiming") >= 0.5
end

-- T-148 step 2: the block's threat read (Bot.ThreatRead).
function BotBrain.threatOn(): boolean
	return Tune.get("Bot.ThreatRead") >= 0.5
end

-- T-148: a live ball of kind `kind` the take-off read covers: a Set, and with Bot.ThreatRead an opponent's pass or dig
-- (it may still be attacked on the next touch: an ape). The touch count is the caller's (attackTakeoff).
function BotBrain.threatKind(kind: string?): boolean
	return kind == "Set" or (BotBrain.threatOn() and (kind == "Receive" or kind == "Dig"))
end

-- T-148: an airborne opponent faces its attack: its flat facing within Bot.ThreatFacingCos of the net (visible; a
-- jump setter faces along the net toward its hitter).
local function facesNet(o: BotView): boolean
	local f = TouchMath.flatUnit(o.facing)
	return f ~= nil and f:Dot(BotBrain.netFacing(o.side)) >= Config.Bot.ThreatFacingCos
end

-- R-176: a read scan's ball position and hitter root per step k (they depend on the step's time and the facing only).
type ReadSteps = { balls: { [number]: Vector3 }, roots: { [number]: Vector3 } }

-- The read's scan: the first running and the first standing contact. `both` = scan on until both are found (R-109);
-- otherwise stop as R-093 does (the first contact without the gate; the first standing one with it).
local function readScan(
	traj: Trajectory.Trajectory,
	o: BotView,
	now: number,
	untilT: number,
	facing: Vector3,
	both: boolean,
	shared: ReadSteps? -- R-176: the step positions shared by the scans of one predictedAttack (same traj / now / facing)
): ReadScan
	local s = Config.Spike
	local steps: ReadSteps = shared or { balls = {}, roots = {} }
	local runRead = Tune.get("Bot.ReadRun") >= 0.5
	local gate = runRead and Tune.get("Bot.ReadRunGate") >= 0.5
	local chargeTime = Tune.get("Jump.ChargeTime")
	local function power(airTau: number): number
		return TouchMath.spikeSpeed(TouchMath.spikeCharge(airTau)) / Tune.get("Spike.MaxSpeed")
	end
	-- A-254 (Bot.ReadTiming 1): the charges the reader tries, most first; at each step the first whose press fits
	-- between now + the reaction and its take-off (and whose walk / run-up the hitter makes in time) is read. A press
	-- the reader can't see yet is one that hasn't happened: so the charge is the visible time to the take-off, the
	-- planner's own charges (attackAt's CHARGES). 0 = Bot.ReadCharge alone (R-075).
	local readCharges: { number } = if BotBrain.readTimingOn()
		then READ_CHARGES
		else { Config.Bot.ReadCharge }
	type ReadJump = {
		lead: number, -- standing: apex time + the charge's fill
		chargeLead: number,
		hand: number,
		tauR: number,
		handR: number,
		offR: Vector3,
		totalR: number,
		pow: number,
		powR: number,
		runup: Vector3, -- T-253 part B slice 5: the running read's run-up (BotBrain.runDist along facing) and its time
		runLead: number,
	}
	local jumps: { ReadJump } = {}
	local topHand, topHandR = -math.huge, -math.huge
	for i, charge in readCharges do
		local chargeLead = charge * chargeTime
		local vy0 = BotBrain.launchVy(charge, false)
		local tau = BotBrain.apexTime(vy0)
		local vyR = BotBrain.launchVy(charge, true)
		local tauR = BotBrain.apexTime(vyR, true)
		local offR, totalR = BotBrain.runCarry(facing, tauR, BotBrain.runTakeoffSpeed(charge)) -- T-253 B slice 5
		local j: ReadJump = {
			lead = tau + chargeLead,
			chargeLead = chargeLead,
			hand = BotBrain.STANDING_Y + s.HandUp + BotBrain.rise(vy0, tau),
			tauR = tauR,
			handR = BotBrain.STANDING_Y + s.HandUp + BotBrain.rise(vyR, tauR, true),
			offR = offR,
			totalR = totalR,
			pow = power(tau),
			powR = power(tauR),
			runup = facing * BotBrain.runDist(charge),
			runLead = BotBrain.runLead(charge),
		}
		jumps[i] = j
		topHand = math.max(topHand, j.hand)
		topHandR = math.max(topHandR, j.handR)
	end
	local r: ReadScan = { powRun = jumps[1].powR, powStand = jumps[1].pow }
	local ready = now + BotLimits.reaction()
	local k = 1
	while true do
		local t = ready + k * BotBrain.READ_STEP
		if t >= untilT - BotBrain.SCAN_TAIL then
			break
		end
		local seen: Vector3? = steps.balls[k]
		local ball: Vector3 = if seen then seen else Trajectory.positionAt(traj, t)
		if not seen then
			steps.balls[k] = ball
		end
		-- R-176: both reads below need the ball under their hand band; a step where neither can use it builds no root
		-- (the same reads, fewer Vector3 operations while the set is still high). A-254: the highest charge's band.
		local runY = runRead and r.tRun == nil and ball.Y <= topHandR + Config.Bot.ReadBand
		local standY = r.tStand == nil and ball.Y <= topHand + Config.Bot.ReadBand
		if not runY and not standY then
			if both and r.tRun ~= nil and r.tStand ~= nil then
				break
			end
			k += 1
			continue
		end
		local seenRoot: Vector3? = steps.roots[k]
		local root: Vector3 = if seenRoot then seenRoot else flat(ball) - facing * s.HandForward
		if not seenRoot then
			steps.roots[k] = root
		end
		local inCourt = root.X * o.side >= BotBrain.NET_CLEAR
			and math.abs(root.X) <= Court.halfLength()
			and math.abs(root.Z) <= Court.halfWidth() + BotBrain.ATTACK_SIDE_SLACK
		if inCourt and runY then
			for _, j in jumps do
				if ball.Y > j.handR + Config.Bot.ReadBand then
					break -- (charges run most first: a lower hand can't take this ball either)
				end
				local takeoff = root - j.offR
				local jumpAt = t - j.tauR
				if
					takeoff.X * o.side >= BotBrain.NET_CLEAR
					and (takeoff + facing * j.totalR).X * o.side >= BotBrain.NET_CLEAR
					and jumpAt - math.max(j.chargeLead, j.runLead) >= ready
					and reach(o, takeoff - j.runup, now, jumpAt - j.runLead)
				then
					r.tRun, r.pRun, r.powRun = t, ball, j.powR
					break
				end
			end
			if r.tRun ~= nil and not gate and not both then
				break -- T-104 part 1: the earliest of the two
			end
		end
		if standY and inCourt then
			for _, j in jumps do
				if ball.Y > j.hand + Config.Bot.ReadBand then
					break
				end
				if t - j.lead >= ready and reach(o, root, now, t - j.lead) then
					r.tStand, r.pStand, r.powStand = t, ball, j.pow
					break
				end
			end
			if r.tStand ~= nil and not both then
				break -- R-093: a standing contact first is read standing; after the running one, the gate decides
			end
		end
		if both and r.tRun ~= nil and r.tStand ~= nil then
			break
		end
		k += 1
	end
	return r
end

-- The earliest tc readPick can return for scan `r` under R-109's pick: nil = no read; -inf = maybe the canonical
-- plan's contact (only one kind in the scan), so it has no bound.
local function readBound(r: ReadScan): number?
	if r.tRun and r.tStand then
		return math.min(r.tRun, r.tStand)
	elseif r.tRun or r.tStand then
		return -math.huge
	end
	return nil
end

-- The read from scan `r`: (tc, contact, speedPower, kind) or nil. `visible` = R-109's pick (Bot.RunKindVisible).
local function readPick(
	r: ReadScan,
	traj: Trajectory.Trajectory,
	o: BotView,
	now: number,
	untilT: number,
	facing: Vector3,
	visible: boolean
): (number?, Vector3?, number?, string?)
	local tRun, pRun, tStand, pStand = r.tRun, r.pRun, r.tStand, r.pStand
	if visible and (tRun or tStand) then
		local seen, full, canon = BotBrain.attackKind(o, traj, now, untilT, facing)
		if full and canon and BotBrain.descentSpikeOn() then
			-- T-234 (Bot.DescentSpike): the hitter waits for its full charge (visible inputs only): the read's own
			-- contact (an apex model) would come before it, so the canonical plan's contact is read
			return canon.tc, Trajectory.positionAt(traj, canon.tc), BotBrain.attackQuality(canon), seen
		elseif seen == "run" and tRun and pRun then
			return tRun, pRun, r.powRun, "run"
		elseif seen == "stand" and tStand and pStand then
			return tStand, pStand, r.powStand, "stand"
		elseif seen and canon then
			-- the scan has only the other kind's contact: the canonical plan's (visible inputs only)
			return canon.tc, Trajectory.positionAt(traj, canon.tc), BotBrain.attackQuality(canon), seen
		end
		-- (no canonical plan: R-093's pick below)
	end
	if tStand and pStand and (tRun == nil or tStand < tRun) then
		return tStand, pStand, r.powStand, "stand"
	elseif tRun == nil or pRun == nil then
		return nil, nil, nil, nil
	elseif tStand == nil or pStand == nil then
		return tRun, pRun, r.powRun, "run"
	elseif Tune.get("Bot.ReadRunGate") < 0.5 then
		return tRun, pRun, r.powRun, "run" -- (unreachable: without the gate the scan stops at the first contact)
	end
	local qStand = BotBrain.planQuality(o, pStand, tStand, now, facing, false) or 0
	local qRun = BotBrain.planQuality(o, pRun, tRun, now, facing, true) or 0
	if BotBrain.runBeatsStandQ(qRun, qStand, pRun.Y, pStand.Y) then
		return tRun, pRun, r.powRun, "run"
	end
	return tStand, pStand, r.powStand, "stand"
end

function BotBrain.readContact(
	traj: Trajectory.Trajectory,
	o: BotView,
	now: number,
	untilT: number,
	facing: Vector3
): (number?, Vector3?, number?, string?)
	local visible = kindVisible()
	return readPick(readScan(traj, o, now, untilT, facing, visible), traj, o, now, untilT, facing, visible)
end

local function predictedAttack(w: World, team: string, untilT: number): PredictedAttack?
	local oppSide = -BotBrain.sideSign(team)
	local facing = BotBrain.netFacing(oppSide)
	local bestT, bestP, bestSp, bestKind = math.huge, nil :: Vector3?, 0, "stand"
	local hitter: BotView? = nil
	local visible = kindVisible()
	-- R-109: every opponent's scan first, then the picks (attackKind) in order of the earliest read each can give,
	-- stopping once none can beat the best: the same read as picking every one (a tie keeps the first in w.bots).
	local cands: { { o: BotView, r: ReadScan, bound: number, i: number } } = {}
	local steps: ReadSteps = { balls = {}, roots = {} } -- R-176: one traj, now and facing for every scan below
	for i, o in w.bots do
		if o.team ~= team and o.id ~= w.toucher and not o.airborne and not o.busy then
			local r = readScan(w.traj, o, w.now, untilT, facing, visible, steps)
			local bound = if visible then readBound(r) else -math.huge
			if bound then
				table.insert(cands, { o = o, r = r, bound = bound, i = i })
			end
		end
	end
	if visible then
		table.sort(cands, function(a, b)
			if a.bound ~= b.bound then
				return a.bound < b.bound
			end
			return a.i < b.i
		end)
	end
	local bestI = math.huge
	for _, c in cands do
		if visible and c.bound > bestT then
			break
		end
		local t, p, sp, kind = readPick(c.r, w.traj, c.o, w.now, untilT, facing, visible)
		if t and p and sp and kind and (t < bestT or (t == bestT and c.i < bestI)) then
			bestT, bestP, bestSp, bestKind, hitter, bestI = t, p, sp, kind, c.o, c.i
		end
	end
	if not bestP or not hitter then
		return nil
	end
	local contact = bestP :: Vector3
	local hw = Court.halfWidth() - 2
	local target = Vector3.new(-oppSide * 30, 0, math.clamp(contact.Z, -hw, hw))
	local spread = BotBrain.readSpread(difficulty(w))
	return {
		hitter = hitter,
		tc = bestT,
		kind = bestKind,
		spread = spread,
		contact = contact,
		speedPower = bestSp,
		spike = (TouchMath.buildSpikeTo(contact, target, bestSp, oppSide, bestT)),
		window = BotBrain.blockWindow(
			w.traj,
			bestT,
			bestSp,
			oppSide,
			w.now,
			untilT,
			spread,
			BotBrain.directionCells(w, team, hitter, contact, bestSp, bestT)
		),
	}
end

-- T-090: the top of a standing block box (Y) at the jump's peak for `charge`.
function BotBrain.blockTop(charge: number): number
	local vy = BotBrain.launchVy(charge, false)
	return BotBrain.STANDING_Y
		+ Tune.get("Block.BoxUp")
		+ Tune.get("Block.Height") / 2
		+ BotBrain.rise(vy, BotBrain.apexTime(vy))
end

-- T-104 part 2: `bp` = the plan the block is for; its crossing goes in the task (the glide's target) only for the
-- blocker whose spot covers it (`main`; a double block's second blocker keeps its own spot).
local function blockTask(
	w: World,
	spot: Vector3,
	side: number,
	jumpAt: number,
	charge: number,
	bp: BlockPlan?,
	main: boolean?
): Task
	local withCross = bp ~= nil and main == true
	return {
		kind = "block",
		goal = BotBrain.blockRoot(spot, side),
		goalAt = jumpAt - charge * Tune.get("Jump.ChargeTime"),
		facing = BotBrain.netFacing(side),
		jumpAt = jumpAt + noise(w),
		jumpCharge = charge,
		running = false,
		blockCross = if withCross then (bp :: BlockPlan).cross else nil,
		crossAt = if withCross then (bp :: BlockPlan).crossAt else nil,
	}
end

-- The block spots for a plan's main spot: that spot, and in 6v6 (Bot.MaxBlockers >= 2) a second one a box width
-- toward the middle of the net.
function BotBrain.blockSpots(spot: Vector3, six: boolean): { Vector3 }
	local spots = { spot }
	if six and Config.Bot.MaxBlockers >= 2 then
		local toward = if spot.Z > 0 then -1 else 1
		local hw = Court.halfWidth() - 1
		local z2 = math.clamp(spot.Z + toward * Tune.get("Block.Width"), -hw, hw)
		table.insert(spots, Vector3.new(spot.X, spot.Y, z2))
	end
	return spots
end

-- T-090 part 9 (A-056): the block's re-read of the attack on the live set, from visible state only (the set's path,
-- the opponents' roots / facing / airborne, never a task, plan or aim commit). An opponent already in the air under
-- the set (attackTakeoff) is read from its arc: the contact where the set meets its hand column (predictContact), the
-- speed its jump timing gives (`takeoffAt(id)` = when this team first saw it in the air), the window
-- +- Bot.ReadSpreadFloor (the contact is visible now, only the frame is unknown). Before any take-off, the read is the
-- same one the plan made (predictedAttack) from where the hitters stand now. nil = no read.
function BotBrain.blockReread(w: World, team: string, takeoffAt: (id: number) -> number): BlockPlan?
	local side = BotBrain.sideSign(team)
	local untilT = BotBrain.planEnd(w.plan)
	local window: { Trajectory.Trajectory }
	local hitter = BotBrain.attackTakeoff(w, team)
	if hitter then
		local tc, at, _, placeAt = BotBrain.predictContact(w.traj, hitter, w.now, untilT)
		if not tc or not at then
			return nil
		end
		local sp = TouchMath.spikeSpeed(TouchMath.spikeCharge(tc - takeoffAt(hitter.id)))
			/ Tune.get("Spike.MaxSpeed")
		window = BotBrain.readWindow(
			w.traj,
			tc,
			placeAt,
			sp,
			-side,
			w.now,
			untilT,
			Config.Bot.ReadSpreadFloor,
			BotBrain.directionCells(w, team, hitter, at, sp, tc)
		)
	else
		local pa = predictedAttack(w, team, untilT)
		if not pa then
			return nil
		end
		window = pa.window
	end
	if #window == 0 then
		return nil
	end
	return BotBrain.blockPlanWindow(window, side)
end

-- T-090 part 9: seconds between a blocker's re-reads at difficulty `d` (Bot.BlockReaimEvery at 1, x (1 +
-- Bot.BlockReaimSlow) at 0); 0 = no re-read.
function BotBrain.reaimEvery(d: number): number
	return Tune.get("Bot.BlockReaimEvery") * (1 + (1 - math.clamp(d, 0, 1)) * Config.Bot.BlockReaimSlow)
end

-- T-090 part 9: how late a re-read reaches the blocker's feet: its reaction at `d` + Bot.VirtualLatency.
function BotBrain.reaimDelay(d: number): number
	return BotBrain.reaction(d) + BotLimits.get("VirtualLatency")
end

-- T-090 part 9c ------------------------------------------------------------------------------------------------------

-- One of the hitter's lanes as the block sees it: where (Z, Y) and when its spike crosses the net plane, and its share
-- of the read's lane mass.
export type BlockLane = { z: number, y: number, t: number, p: number }

-- A lane's spike path past the net and its flight (seconds from its t0 to the landing).
export type LanePath = { traj: Trajectory.Trajectory, flight: number }

-- A blocker's jump option: its root spot, take-off, charge, the share of the lanes it takes away (marginal on the
-- lanes already covered) and its kind ("plan" = the read's charge and take-off, "peak" = uncharged, peaking at the
-- crossing, "cpeak" = R-184 / A-155: the highest charge that still fits from the arrival, peaking at the crossing
-- (Bot.ChargedPeak only), "late" = uncharged, taking off on arrival, still rising at the crossing).
-- A-155 (logging only, "cpeak" only): `alt` = the best other option's value at the same spot, `unc` = the bot's best
-- option that is not a cpeak over every spot this round (searchBlock), both 0 when there is none.
export type BlockOption = {
	spot: Vector3,
	jumpAt: number,
	charge: number,
	value: number,
	kind: string,
	alt: number?,
	unc: number?,
}

-- The hitter's lanes on the read `pa` (the set `traj`): a straight spike at the read's speed from the read's contact
-- at tc - spread, tc and tc + spread (inside (now, untilT)) to every Bot.ReadCell target cell, kept if it crosses the
-- net plane above the net. Every lane has the same share (sum 1): the hitter's lane odds before any block or defender.
-- Also returns each lane's spike path and flight (same index; T-097 part 2 slice 2b: where a defender would dig it).
function BotBrain.blockLanes(
	traj: Trajectory.Trajectory,
	pa: PredictedAttack,
	now: number,
	untilT: number
): ({ BlockLane }, { LanePath })
	local lanes: { BlockLane } = {}
	local paths: { LanePath } = {}
	local hitterSide = pa.hitter.side
	local cells = BotTeam.targetCells(hitterSide, Config.Bot.ReadCell)
	local times: { number } = if pa.spread > 1e-6
		then { pa.tc - pa.spread, pa.tc, pa.tc + pa.spread }
		else { pa.tc }
	local netTop = Config.Court.NetHeight + Config.Ball.Diameter / 2
	for _, t in times do
		if t > now and t < untilT then
			local c = Trajectory.positionAt(traj, t)
			for _, cell in cells do
				local path, _, flight = TouchMath.buildSpikeTo(c, cell, pa.speedPower, hitterSide, t)
				local tX = if path then Trajectory.planeCrossTime(path, "X", 0) else nil
				if path and tX and flight then
					local x = Trajectory.positionAt(path, tX)
					if x.Y >= netTop then
						table.insert(lanes, { z = x.Z, y = x.Y, t = tX, p = 0 })
						table.insert(paths, { traj = path, flight = flight })
					end
				end
			end
		end
	end
	for _, l in lanes do
		l.p = 1 / #lanes
	end
	return lanes, paths
end

-- The top (Y) of a standing block box `tau` s after a take-off at `charge` (nil = on the ground or landed).
function BotBrain.blockTopAt(charge: number, tau: number): number?
	local vy = BotBrain.launchVy(charge, false)
	if tau < 0 or tau > BotBrain.airTime(vy) then
		return nil
	end
	return BotBrain.STANDING_Y
		+ Tune.get("Block.BoxUp")
		+ Tune.get("Block.Height") / 2
		+ BotBrain.rise(vy, tau)
end

-- R-176: BotBrain.blockTopAt for one `charge` over many taus (blockLaneValue's lanes): the launch speed, air time,
-- float window / cut and box offset are read once. The same calls on the same numbers, so the same tops.
type BlockTops = { vy: number, air: number, base: number, w: number, c: number }
local function blockTops(charge: number): BlockTops
	local vy = BotBrain.launchVy(charge, false)
	return {
		vy = vy,
		air = BotBrain.airTime(vy),
		base = BotBrain.STANDING_Y + Tune.get("Block.BoxUp") + Tune.get("Block.Height") / 2,
		w = BotBrain.window(),
		c = BotBrain.cut(),
	}
end
local function blockTopWith(k: BlockTops, tau: number): number?
	if tau < 0 or tau > k.air then
		return nil
	end
	return k.base + JumpMath.riseAfter(k.vy, tau, BotBrain.G, k.w, k.c)
end

-- The share of `lanes` (indices `idx`, nil = all) a block box at net Z `z`, from a take-off at `jumpAt` with `charge`,
-- takes away: lanes crossing inside its Z span (Block.Width + the ball) with the whole ball below the box top's wipe
-- band (Spike.WipeBandHeight) at their crossing time count +share (a real block); lanes that only reach the band or
-- skim the top (up to a ball radius over it) are wiped on (often out off the hands) and count +share x
-- Bot.BlockWipeShare (1 = like a real block: the hitter avoids them too). `covered` lanes (met by an earlier box) are skipped; `mark` = also mark the ones it meets covered.
function BotBrain.blockLaneValue(
	lanes: { BlockLane },
	idx: { number }?,
	z: number,
	jumpAt: number,
	charge: number,
	covered: { [number]: boolean }?,
	mark: boolean?
): number
	local half = BotBrain.blockHalfSpan()
	local r = Config.Ball.Diameter / 2
	local sum = 0
	local tops = blockTops(charge) -- R-176: read once per call
	local wipeShare = Tune.get("Bot.BlockWipeShare")
	local function one(i: number)
		local l = lanes[i]
		if (covered and covered[i]) or math.abs(l.z - z) > half then
			return
		end
		local top = blockTopWith(tops, l.t - jumpAt)
		if not top or l.y > top + r then
			return
		end
		if l.y + r <= top - Config.Spike.WipeBandHeight then
			sum += l.p
		else
			sum += l.p * wipeShare
		end
		if mark and covered then
			covered[i] = true
		end
	end
	if idx then
		for _, i in idx do
			one(i)
		end
	else
		for i = 1, #lanes do
			one(i)
		end
	end
	return sum
end

-- R-184: Bot.ChargedPeak (bestBlockOption's charged peak option) is on. A-155 step 3: 1 = the narrowed rule
-- (BotBrain.blockOptionsFor): a cpeak only on a quick read (BotBrain.quickRead) and only for a bot with no other
-- option worth Bot.MinBlockValue, so it turns a no-block into a block and never stretches an existing block.
function BotBrain.chargedPeakOn(): boolean
	return Tune.get("Bot.ChargedPeak") >= 0.5
end

-- A-155 step 3: the read is a quick: its contact comes at most halfway between the Quick and Medium tempo flights
-- (TouchMath.setTempoTime) after the ball's last touch (the set or the pass: `w.traj`'s t0). Visible state only.
function BotBrain.quickRead(w: World, pa: PredictedAttack): boolean
	if not w.traj then
		return false
	end
	local lim = (TouchMath.setTempoTime("Quick") + TouchMath.setTempoTime("Medium")) / 2
	return pa.tc - w.traj.t0 <= lim
end

-- R-184: the highest charge up to bp.charge (21 steps) whose jump peaks at bp.crossAt with its charge starting at or
-- after `from`: (jumpAt, charge), or nil when not even an uncharged jump fits. The charge start (crossAt - apex(c) -
-- c x ChargeTime) only falls as c grows, so the first fit from the top is the highest.
function BotBrain.chargedPeak(bp: BlockPlan, from: number): (number?, number)
	local ct = Tune.get("Jump.ChargeTime")
	local n = 20
	for i = 0, n do
		local c = bp.charge * (1 - i / n)
		local j = bp.crossAt - BotBrain.apexTime(BotBrain.launchVy(c, false))
		if j - c * ct >= from - 1e-9 then
			return j, c
		end
	end
	return nil, 0
end

-- A-164 step 3 (Q-119): Bot.BlockWipeAware is on.
-- R-192: whether the touch-3 plan on our own set gives the attack to the set plan's hitter (Bot.PlannedHitter).
function BotBrain.plannedHitterOn(): boolean
	return Tune.get("Bot.PlannedHitter") >= 0.5
end

-- R-192: the set plan's hitter for the touch-3 plan: the `setFor` of a teammate's task before this plan (the setter's
-- set task, BotBrain.assign touch 2). nil = none (flag 0, a human setter, a fall-back set with no hitter).
function BotBrain.setForOf(prev: { [number]: Task }?, mine: { BotView }): number?
	if prev == nil or not BotBrain.plannedHitterOn() then
		return nil
	end
	for _, b in mine do
		local t = prev[b.id]
		if t and t.kind == "set" and t.setFor then
			return t.setFor
		end
	end
	return nil
end

export type AttackOption = { bot: BotView, plan: AttackPlan }

-- R-192: the touch-3 attacker among the candidates' attack plans on our set: the earliest contact (the first of equal
-- ones), or (Bot.PlannedHitter 1) the set plan's hitter `planned` whenever it has a plan.
-- The earliest-contact rule is the intended one (R-192, Q-130): on 78 % of middle sets an outside running in from the
-- pin meets the quick ~0.03 s before the middle it was set for, and that swap is worth side-out +9.9 / kill +4.3 over
-- forcing the planned middle (the blockers charged for the middle stop it: block touch 18.0 -> 36.6 % on middle/b3).
-- So the set plan's "hitter" is often not the attacker; a set choice that values the hitter must predict this pick.
function BotBrain.pickAttacker(options: { AttackOption }, planned: number?): AttackOption?
	local best: AttackOption? = nil
	for _, o in options do
		if planned ~= nil and o.bot.id == planned and not BotBrain._pickEarliestForTests then
			return o
		end
		if best == nil or o.plan.tc < (best :: AttackOption).plan.tc then
			best = o
		end
	end
	return best
end

-- Mutation hook (tests only): pickAttacker ignores the planned hitter (the pre-R-192 earliest-contact rule).
BotBrain._pickEarliestForTests = false

-- A-178 (Q-130 item 2): the set choice predicts the touch-3 attacker (Bot.SetPredictsHitter).
function BotBrain.setPredictsHitterOn(): boolean
	return Tune.get("Bot.SetPredictsHitter") >= 0.5
end

-- T-233 (Bot.BlockersFromSet): the set choice counts an option's blockers from the set's contact, not from now.
function BotBrain.blockersFromSetOn(): boolean
	return Tune.get("Bot.BlockersFromSet") >= 0.5
end

-- T-233: the seconds of `left` (from now until the hitter meets the set) the opponents' block can use: all of it at
-- Bot.BlockersFromSet 0 (before T-233); at 1 only the part after the set's contact at `setAt` (they read the set
-- when it is made). Never more than `left`.
function BotBrain.setBlockWindow(left: number, setAt: number, now: number): number
	if BotBrain._setBlockWindowNowForTests or not BotBrain.blockersFromSetOn() then
		return left
	end
	return left - math.max(setAt - now, 0)
end

BotBrain._setBlockWindowNowForTests = false -- T-233 mutation: the window always from now

BotBrain._predictPlannedForTests = false -- A-178 mutation: predictAttacker plans the option's own hitter only

-- A-178: the touch-3 attacker on a planned set path `setTraj` whose set contact is at `at` (our side `side`, the setter
-- `setterId` excluded): the touch-3 plan's own pick (BotBrain.pickAttacker, the earliest contact) over the attack plans
-- (planAttackChoice on the canonical grid) of our grounded, free teammates, planned as the touch-3 plan will: from the
-- set contact, each bot where it will be by then (moved at its cruise speed toward its goal and stopped there): the
-- option's hitter `hitter` toward `approach`, every other bot toward its transition spot (BotBrain.phaseSpot). Our own
-- team's plan only (no opponent state). nil = nobody can attack that set.
function BotBrain.predictAttacker(
	w: World,
	mine: { BotView },
	setterId: number,
	setTraj: Trajectory.Trajectory,
	side: number,
	at: number,
	hitter: number,
	approach: Vector3
): AttackOption?
	local facing = BotBrain.netFacing(side)
	local untilT = BotBrain.planEnd(BallSim.plan(setTraj))
	local dt = math.max(at - w.now, 0)
	local options: { AttackOption } = {}
	for _, b in mine do
		if
			b.id ~= setterId
			and not b.busy
			and not b.airborne
			and (not BotBrain._predictPlannedForTests or b.id == hitter)
		then
			local goal = if b.id == hitter then approach else BotBrain.phaseSpot(b, "transition")
			local d = flatDist(b.pos, goal)
			local v = table.clone(b)
			if d > 1e-6 then
				local dir = (flat(goal) - flat(b.pos)) / d
				v.pos = b.pos + dir * math.min(speedOf(b) * dt, d)
			end
			local a = BotBrain.planAttackChoice(v, setTraj, at, untilT, facing, nil)
			if a then
				table.insert(options, { bot = b, plan = a })
			end
		end
	end
	return BotBrain.pickAttacker(options, nil)
end

function BotBrain.blockWipeAwareOn(): boolean
	return Tune.get("Bot.BlockWipeAware") >= 0.5
end

BotBrain._topHiOffForTests = false -- A-171 (a) mutation: the top check reads only the middle crossing (A-164 step 3)

-- A-164 step 3: a box from a take-off at `jumpAt` with `charge` meets the plan's read crossing clean: it is in the air at
-- bp.crossAt and the whole ball at bp.cross is below its top's Spike.WipeBandHeight band (blockLaneValue's real block).
-- A-171 (a): and it tops the window's highest crossing in its span (bp.hi at bp.hiAt) the same way, so a ball over the
-- top of the box (or in its wipe band) on any lane the box meets fails too.
function BotBrain.blockClean(bp: BlockPlan, jumpAt: number, charge: number): boolean
	local r = Config.Ball.Diameter / 2
	local band = Config.Spike.WipeBandHeight
	local top = BotBrain.blockTopAt(charge, bp.crossAt - jumpAt)
	if top == nil or bp.cross.Y + r > top - band + 1e-9 then
		return false
	end
	local hi, hiAt = bp.hi, bp.hiAt
	if hi == nil or hiAt == nil or BotBrain._topHiOffForTests then
		return true
	end
	local topHi = BotBrain.blockTopAt(charge, hiAt - jumpAt)
	return topHi ~= nil and hi.Y + r <= topHi - band + 1e-9
end

BotBrain._wipeAwareOffForTests = false -- A-164 step 3 mutation: wipeAwareJump finds nothing (the old timings stand)

-- A-164 step 3: the clean take-off for plan `bp` (blockClean, and the ball centre not under the box bottom), the
-- charge (21 steps 0..1) starting at or after `from` and the take-off at or after `jMin`: per charge the box peaks at
-- the crossing when that fits, else it rises through it from the earliest take-off. Of those, the one whose box centre
-- is nearest the crossing height (blockPlanWindow's own aim); ties keep the lower charge. A box falling through the
-- crossing is never needed for the middle crossing alone: the same top from a peaking lower charge takes off later with
-- less to charge. A-171 (a): every candidate must also top the highest crossing (blockClean), and each charge also tries
-- the take-off that peaks on that crossing's time (full charge included). Returns (jumpAt, charge), or nil when none fits.
function BotBrain.wipeAwareJump(bp: BlockPlan, from: number, jMin: number): (number?, number)
	if BotBrain._wipeAwareOffForTests then
		return nil, 0
	end
	local ct = Tune.get("Jump.ChargeTime")
	local half = Tune.get("Block.Height") / 2
	local y = bp.cross.Y
	local lo = y + Config.Ball.Diameter / 2 + Config.Spike.WipeBandHeight
	local bestJ: number?, bestC, bestD = nil, 0, math.huge
	local function consider(c: number, j: number)
		if j < bp.crossAt then
			local top = BotBrain.blockTopAt(c, bp.crossAt - j)
			if top and top >= lo - 1e-9 and top - 2 * half <= y and BotBrain.blockClean(bp, j, c) then
				local d = math.abs(top - half - y)
				if d < bestD - 1e-9 then
					bestJ, bestC, bestD = j, c, d
				end
			end
		end
	end
	local hiAt = if BotBrain._topHiOffForTests then nil else bp.hiAt
	for i = 0, 20 do
		local c = i / 20
		local apex = BotBrain.apexTime(BotBrain.launchVy(c, false))
		local early = math.max(from + c * ct, jMin)
		consider(c, math.max(bp.crossAt - apex, early))
		-- A-171 (a): or peaking on the highest crossing (the box tops it when it peaks there), when that is another time
		if hiAt and math.abs(hiAt - bp.crossAt) > 1e-6 then
			consider(c, math.max(hiAt - apex, early))
		end
	end
	return bestJ, bestC
end

-- The best jump option for a bot arriving at block spot `spot` at `arriveAt` (absolute), on the plan `bp` (its charge
-- and take-off, its crossing time), now `now` (a take-off must be after it, `dt` = one frame): "plan" if it is there by
-- the plan's charge start, "peak" (uncharged, peaking at the crossing) if there by that take-off (R-184: or charged as
-- high as still fits from its arrival, BotBrain.chargedPeak: "cpeak", A-155), "late" (uncharged,
-- on arrival) if that is still before the crossing. Ties keep the earlier kind. nil = none reachable.
function BotBrain.bestBlockOption(
	lanes: { BlockLane },
	idx: { number }?,
	spot: Vector3,
	arriveAt: number,
	bp: BlockPlan,
	now: number,
	dt: number,
	covered: { [number]: boolean }?,
	allowCpeak: boolean? -- A-155: nil = Bot.ChargedPeak (BotBrain.chargedPeakOn); the gated callers pass their gate
): BlockOption?
	local best: BlockOption? = nil
	local other = 0 -- A-155: the best value that is not a cpeak
	-- A-164 step 3 (Bot.BlockWipeAware): an option whose box leaves the read crossing in its wipe band takes the clean
	-- take-off instead (charged from arrival, after now; found once per call), keeping its kind. A-171 (a): clean also
	-- tops the window's highest crossing (BotBrain.blockClean), and with no clean take-off the option is dropped (no
	-- block from it; none left = nil, the plan's no-block fall-back)
	local wipeAware = BotBrain.blockWipeAwareOn()
	local waSearched, waJ, waC = false, nil :: number?, 0
	local function try(jumpAt: number, charge: number, kind: string)
		if wipeAware and not BotBrain.blockClean(bp, jumpAt, charge) then
			if not waSearched then
				waSearched = true
				waJ, waC = BotBrain.wipeAwareJump(bp, math.max(arriveAt, now + dt), now + dt)
			end
			if not waJ then
				return
			end
			jumpAt, charge = waJ :: number, waC
		end
		local v = BotBrain.blockLaneValue(lanes, idx, spot.Z, jumpAt, charge, covered, false)
		if kind ~= "cpeak" then
			other = math.max(other, v)
		end
		if not best or v > best.value + 1e-9 then
			best = { spot = spot, jumpAt = jumpAt, charge = charge, value = v, kind = kind }
		end
	end
	local ct = Tune.get("Jump.ChargeTime")
	local planStart = bp.jumpAt - bp.charge * ct
	if planStart > now and arriveAt <= planStart then
		try(bp.jumpAt, bp.charge, "plan")
	end
	local peakAt = bp.crossAt - BotBrain.apexTime(BotBrain.launchVy(0, false))
	if bp.charge > 0 and peakAt > now and arriveAt <= peakAt then
		try(peakAt, 0, "peak")
	end
	-- R-184 (Bot.ChargedPeak): too late for the plan's charge start but early enough to charge some: the highest charge
	-- up to the plan's whose jump peaks at the crossing and whose charge starts on arrival (after now), as retimeBlock
	-- does on the take-off read. On a fast set the plan's charge start is about the set contact, so without it every
	-- blocker falls to an uncharged box.
	local cpeakOk = if allowCpeak == nil then BotBrain.chargedPeakOn() else allowCpeak
	if bp.charge > 0 and not (planStart > now and arriveAt <= planStart) and cpeakOk then
		local j, c = BotBrain.chargedPeak(bp, math.max(arriveAt, now + dt))
		if j and c > 0 then
			try(j, c, "cpeak")
		end
	end
	local lateAt = math.max(arriveAt, now + dt)
	if lateAt > peakAt and lateAt < bp.crossAt then
		try(lateAt, 0, "late")
	end
	if best and best.kind == "cpeak" then
		best.alt = other
	end
	return best
end

-- T-090 part 9c: the greedy block-spot search. Each round, every eligible front-row bot (grounded, not busy, not used)
-- scores the read's ideal spot and every Bot.BlockSpotStep along the net (X = side x 1.5) by its best option's
-- marginal lane share (bestBlockOption on the lanes not yet covered); the best (bot, option) goes up if it is worth
-- >= Bot.MinBlockValue, its lanes are covered, and the next round looks for the next blocker (up to `maxN`). Ties: the
-- ideal spot first, then the grid from -Z, bots nearest the ideal spot first. Returns the chosen options by bot id (in
-- order) and, per eligible bot that stayed down, its best option's marginal value after the search (`leftValue`).
-- `forced` (the audit of part 7's blocks): those picks go up first (their values filled in) and nothing else is picked.
export type BlockPick = { b: BotView, o: BlockOption }

BotBrain._ungatedCpeakForTests = false -- A-155 mutation: Bot.ChargedPeak 1 without the narrowing (both gates off)
BotBrain._cpeakReadOnlyForTests = false -- A-155 mutation: the quick gate from the read's contact time alone

-- A-155 step 3 (Bot.ChargedPeak 1, the narrowed rule): one bot's best block option at each candidate spot k
-- (`spotOf(k)`, arriving at `arriveOf(spot)`; spots with no lanes in `idxs[k]` skipped) and `unc` = its best option
-- that is not a cpeak over every spot. A cpeak is offered only when `quick` (BotBrain.quickRead) and `unc` <
-- Bot.MinBlockValue; otherwise the spots are scored again without it. Returns (options by k, unc, cpeak allowed).
function BotBrain.blockOptionsFor(
	lanes: { BlockLane },
	idxs: { { number } },
	n: number,
	spotOf: (number) -> Vector3,
	arriveOf: (Vector3) -> number,
	bp: BlockPlan,
	now: number,
	dt: number,
	covered: { [number]: boolean }?,
	quick: boolean
): ({ [number]: BlockOption }, number, boolean)
	local function pass(allow: boolean): ({ [number]: BlockOption }, number, boolean)
		local opts: { [number]: BlockOption } = {}
		local unc = 0
		local anyCpeak = false
		for k = 1, n do
			if #idxs[k] == 0 then
				continue
			end
			local spot = spotOf(k)
			local o =
				BotBrain.bestBlockOption(lanes, idxs[k], spot, arriveOf(spot), bp, now, dt, covered, allow)
			if o then
				opts[k] = o
				if o.kind == "cpeak" then
					anyCpeak = true
					unc = math.max(unc, o.alt or 0)
				else
					unc = math.max(unc, o.value)
				end
			end
		end
		return opts, unc, anyCpeak
	end
	local on = BotBrain.chargedPeakOn()
	if BotBrain._ungatedCpeakForTests then
		local opts, unc = pass(on)
		return opts, unc, on
	end
	local allow = on and quick
	local opts, unc, anyCpeak = pass(allow)
	if anyCpeak and unc >= Tune.get("Bot.MinBlockValue") then
		-- it has a block worth taking without the longer hang: no cpeak for it
		local again = pass(false)
		return again, unc, false
	end
	return opts, unc, allow
end

-- The candidate block spots along the net (the read's ideal spot first, then every Bot.BlockSpotStep from -Z) and, per
-- spot, the lanes inside its box's Z span.
local function blockSpotGrid(bp: BlockPlan, lanes: { BlockLane }): ({ number }, { { number } })
	local hw = Court.halfWidth() - 1
	local step = Config.Bot.BlockSpotStep
	local zs: { number } = { math.clamp(bp.spot.Z, -hw, hw) }
	local n = math.floor(2 * hw / step + 1e-6)
	for i = 0, n do
		table.insert(zs, -hw + i * step)
	end
	local half = BotBrain.blockHalfSpan()
	local idxs: { { number } } = {}
	for k, z in zs do
		local idx = {}
		for i, l in lanes do
			if math.abs(l.z - z) <= half then
				table.insert(idx, i)
			end
		end
		idxs[k] = idx
	end
	return zs, idxs
end

local function searchBlock(
	w: World,
	mine: { BotView },
	six: boolean,
	bp: BlockPlan,
	lanes: { BlockLane },
	side: number,
	maxN: number,
	forced: { BlockPick }?,
	quick: boolean -- A-155: the read is a quick (BotBrain.quickRead)
): ({ BlockPick }, { [number]: number })
	local zs, idxs = blockSpotGrid(bp, lanes)
	local eligible: { BotView } = {}
	for _, b in nearestFirst(mine, bp.spot) do
		if (not six or BotTeam.isFront(positionOf(b))) and not b.airborne and not b.busy then
			table.insert(eligible, b)
		end
	end
	local reaction = reactionOf(w)
	local covered: { [number]: boolean } = {}
	local used: { [number]: boolean } = {}
	local picks: { BlockPick } = {}
	local leftValue: { [number]: number } = {}
	local minV = Tune.get("Bot.MinBlockValue")
	local pre: { BlockPick } = forced or {}
	for _, pk in pre do
		local o = pk.o
		o.value = BotBrain.blockLaneValue(lanes, nil, o.spot.Z, o.jumpAt, o.charge, covered, true)
		used[pk.b.id] = true
		table.insert(picks, pk)
	end
	while true do
		local best: BlockPick? = nil
		for _, b in eligible do
			if used[b.id] then
				continue
			end
			local mineBest: BlockOption? = nil
			-- A-155: this bot's options per spot (the narrowed cpeak) and its best option that is not a cpeak
			local opts, unc = BotBrain.blockOptionsFor(lanes, idxs, #zs, function(k: number): Vector3
				return Vector3.new(side * 1.5, BotBrain.STANDING_Y, zs[k])
			end, function(spot: Vector3): number
				return w.now + reaction + flatDist(b.pos, BotBrain.blockRoot(spot, side)) / speedOf(b)
			end, bp, w.now, w.dt, covered, quick)
			for k = 1, #zs do
				local o = opts[k]
				if o and (not mineBest or o.value > mineBest.value + 1e-9) then
					mineBest = o
				end
			end
			if mineBest and mineBest.kind == "cpeak" then
				mineBest.unc = unc
			end
			leftValue[b.id] = if mineBest then mineBest.value else 0
			if mineBest and (not best or mineBest.value > best.o.value + 1e-9) then
				best = { b = b, o = mineBest }
			end
		end
		if forced or not best or best.o.value < minV or #picks >= maxN then
			break
		end
		local pick = best :: BlockPick
		used[pick.b.id] = true
		leftValue[pick.b.id] = nil
		BotBrain.blockLaneValue(lanes, nil, pick.o.spot.Z, pick.o.jumpAt, pick.o.charge, covered, true)
		table.insert(picks, pick)
	end
	return picks, leftValue
end

-- T-097 part 2 slice 2b: the dig reach gate on one lane (as intentDefence's): `b` runs to the lane's receive point (its
-- path through standing height + 0.2) by the ball's time there - 0.1, or a dive on the path makes it (no rng).
function BotBrain.canDig(w: World, b: BotView, lp: LanePath): boolean
	local tR = Trajectory.timeAtHeight(lp.traj, BotBrain.STANDING_Y + 0.2)
	if tR == nil then
		return false
	end
	local p = Trajectory.positionAt(lp.traj, tR)
	return reachW(w, b, Vector3.new(p.X, BotBrain.STANDING_Y, p.Z), tR - 0.1)
		or diveStart(w, b, lp.traj, lp.traj.t0 + lp.flight) ~= nil
end

-- T-097 part 2 slice 2b (behind Bot.IntentBoard, 6v6): the block is a board claim, not a separate allocator. One
-- TeamIntent auction on the hitter's lanes (BotBrain.blockLanes: before any block or defender, equal shares):
--   * a front-row bot's block options: one per candidate spot along the net (blockSpotGrid) whose best jump
--     (bestBlockOption: plan / peak / late, from the bot's arrival there) takes >= Bot.MinBlockValue; its area = the
--     lanes that box meets ("block:<k>"; the jump's timing is the option's own reach gate), at a cost of
--     Bot.MinBlockValue (the jump takes the bot out of the next touch: a block must take that much more than a dig);
--   * every bot's dig options: one per lane, stand at that lane's receive point (its spike path through standing
--     height + 0.2); area = the lanes whose receive points are within BotTeam.reach() of it ("dig:<i>"), gated like
--     intentDefence (a run by the ball's time there - 0.1, or a dive on the lane's path);
--   * a grounded human covers the lanes within reach of where it stands (visible state; TeamIntent puts it first);
--   * the order: each bot's arrival at its nearest option point; ties by a seed from the crossing time.
-- So joining the block or staying back is decided by the marginal lane mass the shadow takes versus a dig, after the
-- claims ahead of the bot: nothing says how many go up or who. A-103 (b): a block claim takes only Bot.BlockStopShare
-- of its lanes' mass (TeamIntent), so the join test runs on the discounted gain and a lane under the block keeps the
-- rest open for a digger behind it. The rules cap (`maxN`): the first maxN block claims in
-- the board's order go up, and a bot past them bids again without its block options. Returns the blocks (main first:
-- the largest gain), `leftValue` per front-row bot left down (its best block's share of the lanes no other claim
-- takes, discounted by Bot.BlockStopShare as on the board, minus its own claim's gain; the audit's noTry), the board, and how many front-row bots had a block worth
-- >= Bot.MinBlockValue but claimed something else (stayed back).
function BotBrain.blockBoard(
	w: World,
	team: string,
	mine: { BotView },
	bp: BlockPlan,
	lanes: { BlockLane },
	paths: { LanePath },
	side: number,
	maxN: number,
	quick: boolean? -- A-155: the read is a quick (BotBrain.quickRead; nil = no)
): ({ BlockPick }, { [number]: number }, TeamIntent.Board, number)
	local six = #mine == 6
	local yR = BotBrain.STANDING_Y + 0.2
	local cells: { TeamIntent.Cell } = {}
	local pRs: { [number]: Vector3 } = {}
	for i, l in lanes do
		cells[i] = { cell = Vector3.new(i, 0, 0), p = l.p }
		local lp = paths[i]
		local tR = Trajectory.timeAtHeight(lp.traj, yR)
		if tR then
			pRs[i] = Trajectory.positionAt(lp.traj, tR)
		end
	end
	local function ground(p: Vector3): Vector3
		return Vector3.new(p.X, BotBrain.STANDING_Y, p.Z)
	end
	local radius = BotTeam.reach()
	local r2 = radius * radius
	local function near(at: Vector3): { number }
		local out: { number } = {}
		local ax, az = at.X, at.Z
		for j = 1, #lanes do
			local p = pRs[j]
			if p then
				local dx, dz = p.X - ax, p.Z - az
				if dx * dx + dz * dz <= r2 then
					table.insert(out, j)
				end
			end
		end
		return out
	end
	-- Each lane's dig area, once (every bot's "dig:<i>" option covers the same lanes).
	local digArea: { [number]: { number } } = {}
	for i = 1, #lanes do
		local p = pRs[i]
		if p then
			digArea[i] = near(p)
		end
	end
	local zs, idxs = blockSpotGrid(bp, lanes)
	-- The block options' order (TeamIntent keeps the first of equal gains): nearest the read's ideal spot first, then
	-- nearer the middle of the net, so the two pins are mirror images (the grid itself runs from -Z).
	local ks: { number } = {}
	for k = 1, #zs do
		table.insert(ks, k)
	end
	table.sort(ks, function(a: number, b: number): boolean
		local da, db = math.abs(zs[a] - zs[1]), math.abs(zs[b] - zs[1])
		if math.abs(da - db) > 1e-9 then
			return da < db
		end
		if math.abs(math.abs(zs[a]) - math.abs(zs[b])) > 1e-9 then
			return math.abs(zs[a]) < math.abs(zs[b])
		end
		return a < b
	end)
	local reaction = reactionOf(w)
	local minV = Tune.get("Bot.MinBlockValue")
	local function arriveAtSpot(b: BotView, spot: Vector3): number
		return w.now + reaction + flatDist(b.pos, BotBrain.blockRoot(spot, side)) / speedOf(b)
	end
	local byId: { [number]: BotView } = {}
	local blockOpts: { [number]: { [string]: BlockOption } } = {}
	local cpeakAllowed: { [number]: boolean } = {} -- A-155: the bot's narrowed cpeak gate (blockOptionsFor)
	local hadBlock: { [number]: boolean } = {}
	local front: { BotView } = {}
	local list: { TeamIntent.Member } = {}
	for _, b in mine do
		if b.airborne or b.busy then
			continue
		end
		byId[b.id] = b
		if b.human then
			table.insert(list, {
				id = b.id,
				team = team,
				arrival = 0,
				human = true,
				claim = { key = "human", kind = "cover", area = near(b.pos) },
			})
			continue
		end
		local options: { TeamIntent.Option } = {}
		-- The bot's place in the order = its arrival at its nearest option point (arrival only grows with the distance).
		local nearest: Vector3? = nil
		local nearestD = math.huge
		local function consider(goal: Vector3)
			local d = flatDist(b.pos, goal)
			if d < nearestD then
				nearest, nearestD = goal, d
			end
		end
		local opts: { [string]: BlockOption } = {}
		if not six or BotTeam.isFront(positionOf(b)) then
			table.insert(front, b)
			-- A-155: the bot's options per spot with the narrowed cpeak (BotBrain.blockOptionsFor)
			local byK, _, allowed = BotBrain.blockOptionsFor(lanes, idxs, #zs, function(k: number): Vector3
				return Vector3.new(side * 1.5, BotBrain.STANDING_Y, zs[k])
			end, function(spot: Vector3): number
				return arriveAtSpot(b, spot)
			end, bp, w.now, w.dt, nil, quick == true)
			cpeakAllowed[b.id] = allowed
			for _, k in ks do
				local z = zs[k]
				local o = byK[k]
				if o and o.value >= minV then
					local met: { [number]: boolean } = {}
					BotBrain.blockLaneValue(lanes, idxs[k], z, o.jumpAt, o.charge, met, true)
					local area: { number } = {}
					for i in met do
						table.insert(area, i)
					end
					table.sort(area)
					local key = `block:{k}`
					opts[key] = o
					table.insert(options, { key = key, kind = "block", area = area, cost = minV })
					consider(BotBrain.blockRoot(o.spot, side))
				end
			end
		end
		-- The dig options nearest first (of equal gains the nearest wins; lane order runs from -Z, so it would not mirror).
		local digs: { number } = {}
		local dist: { [number]: number } = {}
		local bx, bz = b.pos.X, b.pos.Z
		for i = 1, #lanes do
			local p = pRs[i]
			if p then
				table.insert(digs, i)
				local dx, dz = p.X - bx, p.Z - bz
				dist[i] = dx * dx + dz * dz
			end
		end
		table.sort(digs, function(x: number, y: number): boolean
			if math.abs(dist[x] - dist[y]) > 1e-9 then
				return dist[x] < dist[y]
			end
			return x < y
		end)
		for _, i in digs do
			table.insert(options, { key = `dig:{i}`, kind = "cover", area = digArea[i] })
			consider(ground(pRs[i] :: Vector3))
		end
		blockOpts[b.id] = opts
		hadBlock[b.id] = next(opts) ~= nil
		local first = if nearest then arrival(w, b, nearest) else math.huge
		table.insert(list, { id = b.id, team = team, arrival = first, options = options })
	end
	local reached: { [number]: { [number]: boolean } } = {}
	local function canCover(m: TeamIntent.Member, cell: Vector3, _t: number, kind: TeamIntent.Kind): boolean
		if kind == "block" then
			return true -- a block option exists only if its jump meets those lanes in time (bestBlockOption)
		end
		local i = math.floor(cell.X + 0.5)
		local b: BotView? = byId[m.id]
		local p: Vector3? = pRs[i]
		if b == nil or p == nil then
			return false
		end
		local memo = reached[m.id]
		if not memo then
			memo = {}
			reached[m.id] = memo
		end
		local hit = memo[i]
		if hit == nil then
			hit = BotBrain.canDig(w, b, paths[i])
			memo[i] = hit
		end
		return hit :: boolean
	end
	local seed = math.floor(bp.crossAt * 60) % 4294967296
	type Up = { pick: BlockPick, gain: number, rank: number }
	local board: TeamIntent.Board
	local ups: { Up } = {}
	local stayBack = 0
	-- The rules cap (maxN): a bot whose block claim comes after the first maxN in the order bids again without its
	-- block options, on a fresh pass (the options only shrink, so this ends; the order stays the same).
	while true do
		board = TeamIntent.new(team)
		TeamIntent.beginAttack(board, 1, TeamIntent.snapshot({ cells = cells, contactAt = bp.crossAt }))
		local claims = TeamIntent.pass(board, team, list, w.now, canCover, seed)
		ups, stayBack = {}, 0
		local over: { [number]: boolean } = {}
		for rank, id in board.order :: { number } do
			local c = claims[id]
			local o = if c then blockOpts[id] and blockOpts[id][c.key] else nil
			if c and o and c.kind == "block" then
				if #ups < maxN then
					table.insert(
						ups,
						{ pick = { b = byId[id], o = table.clone(o) }, gain = c.gain, rank = rank }
					)
				else
					over[id] = true
				end
			elseif hadBlock[id] then
				stayBack += 1
			end
		end
		if next(over) == nil then
			break
		end
		for _, m in list do
			if over[m.id] then
				local kept: { TeamIntent.Option } = {}
				local had: { TeamIntent.Option } = m.options or {}
				for _, o in had do
					if o.kind ~= "block" then
						table.insert(kept, o)
					end
				end
				m.options = kept
				blockOpts[m.id] = {}
			end
		end
	end
	table.sort(ups, function(a: Up, b: Up): boolean
		if math.abs(a.gain - b.gain) > 1e-9 then
			return a.gain > b.gain
		end
		return a.rank < b.rank
	end)
	-- Each block's marginal share in that order (the audit's value).
	local covered: { [number]: boolean } = {}
	local picks: { BlockPick } = {}
	local up: { [number]: boolean } = {}
	for _, u in ups do
		local o = u.pick.o
		o.value = BotBrain.blockLaneValue(lanes, nil, o.spot.Z, o.jumpAt, o.charge, covered, true)
		up[u.pick.b.id] = true
		table.insert(picks, u.pick)
	end
	-- What a front-row bot left down could still add: its best block's share of the lanes nobody else claimed, minus
	-- what its own claim already takes (so the audit's noTry = a block that would beat its claim by MinBlockValue).
	local final = TeamIntent.claims(board)
	local leftValue: { [number]: number } = {}
	for _, b in front do
		if not up[b.id] then
			local others: { [number]: boolean } = {}
			for id, c in final do
				if id ~= b.id then
					for _, i in c.area do
						others[i] = true
					end
				end
			end
			local bestV = 0
			for k, z in zs do
				if #idxs[k] > 0 then
					local spot = Vector3.new(side * 1.5, BotBrain.STANDING_Y, z)
					local o = BotBrain.bestBlockOption(
						lanes,
						idxs[k],
						spot,
						arriveAtSpot(b, spot),
						bp,
						w.now,
						w.dt,
						others,
						cpeakAllowed[b.id] == true
					)
					if o and o.value > bestV then
						bestV = o.value
					end
				end
			end
			local own = final[b.id]
			local share = math.clamp(Tune.get("Bot.BlockStopShare"), 0, 1)
			leftValue[b.id] = math.max(0, bestV * share - (if own then math.max(own.gain, 0) else 0))
		end
	end
	return picks, leftValue, board, stayBack
end

-- The opponents' attack as `team` reads it from the visible set (exposed for the T-097 slice 2b rows).
BotBrain.predictedAttack = predictedAttack

-- Returns the committed block (T-090: BotTeam.BlockView per blocker) and the read of the attack (nil = none).
local function assignBlock(
	w: World,
	team: string,
	mine: { BotView },
	untilT: number,
	tasks: { [number]: Task },
	paIn: PredictedAttack? -- T-148: the take-off read (BotBrain.takeoffBlock); nil = read the set (predictedAttack)
): ({ BotTeam.BlockView }, PredictedAttack?)
	local side = BotBrain.sideSign(team)
	local six = #mine == 6
	local pa = paIn or predictedAttack(w, team, untilT)
	-- A-155: the narrowed cpeak's quick gate: the read is a quick, or the visible set heads to an earlier contact a
	-- front-row opponent can make (A-151's threat; the set read places the middle's quick at the set's destination)
	local quick = pa ~= nil
		and BotBrain.chargedPeakOn()
		and (
			BotBrain.quickRead(w, pa)
			or (not BotBrain._cpeakReadOnlyForTests and BotBrain.quickThreat(w, team, untilT, pa.tc) ~= nil)
		)
	local bp = if pa and #pa.window > 0 then BotBrain.blockPlanWindow(pa.window, side) else nil
	local views: { BotTeam.BlockView } = {}
	local audit = w.blockAudit
	local mode = Tune.get("Bot.PartialBlock")
	local useBoard = six and Tune.get("Bot.IntentBoard") >= 0.5 -- T-097 part 2 slice 2b
	local lanes: { BlockLane }?, paths: { LanePath }? = nil, nil
	if pa and bp and (mode > 0 or audit or useBoard) then
		lanes, paths = BotBrain.blockLanes(w.traj, pa, w.now, untilT)
	end
	local maxN = if six then Config.Bot.MaxBlockers else 1
	-- T-090 part 9c: the searched blocks (a late jump's box top is the one it has at the crossing).
	local function searched(): ({ BotTeam.BlockView }, PredictedAttack?)
		local picks, leftValue =
			searchBlock(w, mine, six, bp :: BlockPlan, lanes :: { BlockLane }, side, maxN, nil, quick)
		for k, pk in picks do
			local o = pk.o
			tasks[pk.b.id] = blockTask(w, o.spot, side, o.jumpAt, o.charge, bp, k == 1)
			local top = BotBrain.blockTopAt(o.charge, (bp :: BlockPlan).crossAt - o.jumpAt)
				or BotBrain.blockTop(o.charge)
			table.insert(views, { pos = o.spot, top = top })
		end
		if audit then
			BotBrain.fillBlockAudit(audit, team, picks, leftValue, #(lanes :: { BlockLane }), maxN)
		end
		return views, pa
	end
	local searchable = lanes ~= nil and #lanes > 0 and bp ~= nil
	if useBoard and searchable and pa then
		-- T-097 part 2 slice 2b: who goes up (and where) is the team board's call; Bot.PartialBlock doesn't apply.
		local plan = bp :: BlockPlan
		local picks, leftValue, _, stayBack = BotBrain.blockBoard(
			w,
			team,
			mine,
			plan,
			lanes :: { BlockLane },
			paths :: { LanePath },
			side,
			maxN,
			quick
		)
		for k, pk in picks do
			local o = pk.o
			tasks[pk.b.id] = blockTask(w, o.spot, side, o.jumpAt, o.charge, bp, k == 1)
			local top = BotBrain.blockTopAt(o.charge, plan.crossAt - o.jumpAt) or BotBrain.blockTop(o.charge)
			table.insert(views, { pos = o.spot, top = top })
		end
		if audit then
			BotBrain.fillBlockAudit(audit, team, picks, leftValue, #(lanes :: { BlockLane }), maxN)
			audit.board = true
			audit.stayBack = stayBack
			audit.readContact = pa.contact
			audit.readTc = pa.tc
			audit.readKind = pa.kind
			audit.readHitter = pa.hitter.id
			audit.readSpot = plan.spot
			audit.spot = if #views > 0 then views[1].pos else nil
		end
		return views, pa
	end
	if mode == 1 and searchable then
		return searched()
	end
	local spots: { Vector3 } = {}
	local jumpAt, charge = 0, 0
	if bp and bp.jumpAt - bp.charge * Tune.get("Jump.ChargeTime") > w.now then
		jumpAt, charge = bp.jumpAt, bp.charge
		spots = BotBrain.blockSpots(bp.spot, six)
	elseif not paIn then
		-- Read-block (no attack plan to read): T-081's tap block under the set's top. (T-148: a take-off read too late
		-- for the plan's jump goes to the search's late jump below instead.)
		local traj = w.traj
		local yA = math.min(Trajectory.positionAt(traj, Trajectory.apexTime(traj)).Y - 0.5, 14.5)
		local tA = Trajectory.timeAtHeight(traj, yA)
		local p = if tA and tA < untilT then Trajectory.positionAt(traj, tA) else nil
		if tA and p and math.abs(p.X) <= 10 and p.X * side < 0 then
			table.insert(spots, Vector3.new(side * 1.5, BotBrain.STANDING_Y, math.clamp(p.Z, -26, 26)))
			jumpAt = tA + 0.05 - BotBrain.apexTime(BotBrain.launchVy(0, false))
			charge = 0
		end
	end
	local used: { [number]: boolean } = {}
	-- One blocker per spot.
	local function goUp(spot: Vector3): boolean
		for _, b in nearestFirst(mine, spot) do
			local front = not six or BotTeam.isFront(positionOf(b))
			if
				front
				and not used[b.id]
				and not b.airborne
				and not b.busy
				and reachW(
					w,
					b,
					BotBrain.blockRoot(spot, side),
					jumpAt - charge * Tune.get("Jump.ChargeTime")
				)
			then
				used[b.id] = true
				tasks[b.id] = blockTask(w, spot, side, jumpAt, charge, bp, #views == 0)
				table.insert(views, { pos = spot, top = BotBrain.blockTop(charge) })
				return true
			end
		end
		return false
	end
	for _, spot in spots do
		goUp(spot)
	end
	if mode == 2 and searchable and #views == 0 then
		return searched() -- part 7 put nobody up: the search's partial / late block instead
	end
	if audit and pa and bp then
		-- Part 9d: the read's contact and the block's spot (the sim log compares them with the real contact).
		audit.readContact = pa.contact
		audit.readTc = pa.tc
		audit.readKind = pa.kind -- R-093
		audit.readHitter = pa.hitter.id
		audit.readSpot = bp.spot
		audit.spot = if #views > 0 then views[1].pos else nil
	end
	if audit and lanes and #lanes > 0 and bp then
		-- Part 7's blocks (or the tap block), audited by the search: what a bot that stayed down could still add.
		local forced: { BlockPick } = {}
		for _, b in mine do
			local spot = if used[b.id] then tasks[b.id].goal else nil
			if spot then
				local o = { spot = spot, jumpAt = jumpAt, charge = charge, value = 0, kind = "plan" }
				table.insert(forced, { b = b, o = o })
			end
		end
		table.sort(forced, function(x, y)
			return x.b.id < y.b.id
		end)
		local picks, leftValue = searchBlock(w, mine, six, bp, lanes, side, maxN, forced, quick)
		BotBrain.fillBlockAudit(audit, team, picks, leftValue, #lanes, maxN)
	end
	return views, pa
end

-- T-090 part 9c: the block audit (sim log): the team, how many went up and their kinds, the lane share their boxes
-- take away (`value`), and `noTry` = a bot that stayed down could still have taken >= Bot.MinBlockValue more while
-- the block had room (fewer than `maxN` went up).
function BotBrain.fillBlockAudit(
	audit: { [string]: any },
	team: string,
	went: { BlockPick },
	leftValue: { [number]: number },
	nLanes: number,
	maxN: number
)
	local kinds: { string } = {}
	local value = 0
	local cpeak: { { [string]: number } }? = nil -- A-155: each cpeak pick's bot, value and best uncharged value
	for _, pk in went do
		table.insert(kinds, pk.o.kind)
		value += pk.o.value
		if pk.o.kind == "cpeak" then
			cpeak = cpeak or {}
			table.insert(cpeak :: any, { id = pk.b.id, value = pk.o.value, unc = pk.o.unc or 0 })
		end
	end
	local noTry = false
	if #went < maxN then
		for _, v in leftValue do
			if v >= Tune.get("Bot.MinBlockValue") then
				noTry = true
			end
		end
	end
	audit.team = team
	audit.went = #went
	audit.kinds = kinds
	audit.cpeak = cpeak
	audit.value = value
	audit.noTry = noTry
	audit.lanes = nLanes
end

-- T-097 part 2 slice 2c (A-100): the per-team memos a driver keeps across plan points (World.intent).
function BotBrain.newIntent(): { [string]: IntentMemo }
	return {}
end

local function sameKey(k: { t0: number, p0: Vector3, v0: Vector3 }?, traj: Trajectory.Trajectory): boolean
	return k ~= nil and k.t0 == traj.t0 and k.p0 == traj.p0 and k.v0 == traj.v0
end

-- A-107 + R-144: `team`'s memo on w's set that holds the planner's base tasks. A new set clears the base. nil with no
-- World.intent.
local function baseMemo(w: World, team: string): IntentMemo?
	local all = w.intent
	if not all then
		return nil
	end
	local m = all[team]
	if m == nil then
		m = { key = nil }
		all[team] = m
	end
	local memo = m :: IntentMemo
	if not sameKey(memo.key, w.traj) then
		memo.key = { t0 = w.traj.t0, p0 = w.traj.p0, v0 = w.traj.v0 }
		memo.base = nil
	end
	return memo
end

-- R-144: the planner's base task for a read member that lost its claim (no pick) while its current task `cur` is an
-- intent run: that task re-stamped at `now` (nil = keep the current task: not an intent one, or no base kept).
local function lostClaimTask(memo: IntentMemo, id: number, cur: Task?, side: number, now: number): Task?
	local base = memo.base and (memo.base :: { [number]: Task })[id]
	if base == nil or cur == nil or cur.defence ~= "intent" then
		return nil
	end
	return baseTaskAt(base.goal, side, now)
end

-- T-090 spec 1: while the opponents' set is in the air, every non-blocker takes a read-defence spot
-- (BotTeam.readDefence) from the visible attack: the predicted hitter, its contact and our own block.
local function readSpots(
	w: World,
	team: string,
	mine: { BotView },
	tasks: { [number]: Task },
	block: { BotTeam.BlockView },
	pa: PredictedAttack
)
	local side = BotBrain.sideSign(team)
	local oppSide = -side
	local visible = BotTeam.visible({
		side = oppSide,
		hitter = pa.hitter.pos,
		facing = pa.hitter.facing,
		contact = pa.contact,
		contactAt = pa.tc,
		speedPower = pa.speedPower,
		blockers = block,
	})
	if Tune.get("Bot.IntentBoard") >= 0.5 then
		-- T-097 part 2: no fixed line / cross / deep / tip / mid order. The team's auction on the lane read (our block,
		-- the defenders where they stand) sends each bot to the receive point of the cell it claimed; a bot with no
		-- reachable uncovered cell keeps its phase spot.
		local list: { BotView } = {}
		local defs: { BotTeam.Defender } = {}
		local reaction = reactionOf(w)
		for _, b in mine do
			if tasks[b.id].kind ~= "block" and not b.airborne and not b.busy then
				table.insert(list, b)
				table.insert(defs, { pos = b.pos, speed = speedOf(b), delay = reaction })
			end
		end
		local odds = BotTeam.laneOdds(visible, visible.blockers, defs)
		local memo = baseMemo(w, team) -- A-107: the defenders now, a fresh board; the memo keeps R-144's base tasks
		if memo then
			-- R-144: the planner's task for each member at this plan point, before the picks overwrite it
			local base: { [number]: Task } = {}
			for _, b in list do
				base[b.id] = tasks[b.id]
			end
			memo.base = base
		end
		local cover = BotBrain.boardCoverSpot(visible) -- A-159
		local picks: { [number]: number }, _board: TeamIntent.Board, covers: { [number]: Vector3 } =
			BotBrain.intentDefence(w, team, list, odds, pa.tc, Config.Bot.CommitMinP, cover)
		local yR = BotBrain.STANDING_Y + 0.2
		for id, i in picks do
			local o = odds[i]
			local tR = Trajectory.timeAtHeight(o.traj, yR) or (o.traj.t0 + o.flight)
			local p = Trajectory.positionAt(o.traj, tR)
			local t = baseTaskAt(Vector3.new(p.X, BotBrain.STANDING_Y, p.Z), side, w.now)
			t.defence = "intent"
			tasks[id] = t
		end
		for id, spot in covers do
			-- A-159: the block cover claim = T-090's tip spot (defence "tip", as board 0's)
			local t = baseTaskAt(spot, side, w.now)
			t.defence = "tip"
			tasks[id] = t
		end
		return
	end
	local members: { BotTeam.ReadMember } = {}
	for _, b in mine do
		if tasks[b.id].kind ~= "block" and not b.airborne and not b.busy then
			table.insert(members, { id = b.id, pos = b.pos, speed = speedOf(b) })
		end
	end
	local spots, roles = BotTeam.readDefence(visible, members)
	for id, spot in spots do
		local t = baseTaskAt(spot, side, w.now)
		t.defence = roles[id]
		tasks[id] = t
	end
end

-- Set choice (T-083, 6v6) --------------------------------------------------------------------------------------------

-- Seconds from now until a set from `p` at `t` toward `point` comes down to hitting height (estimated on the real
-- set path at full power).
-- The height a hitter meets a set at (a half-charged standing jump's hand, 0.3 s up): setArrival's hitting height (the
-- legacy set) and the floor of the set-by-tempo target (A-116 step 2, BotBrain.tempoTarget).
function BotBrain.setHitY(): number
	return BotBrain.STANDING_Y + Tune.get("Spike.HandUp") + BotBrain.rise(BotBrain.launchVy(0.5, false), 0.3)
end

-- A-116 step 2: the full spike's hand: a full-charge standing jump's hand when a full spike charge (Spike.ChargeTime)
-- has been held since take-off (T-263: 0.45 s, was 0.57 s in T-234; HumanSet.spec prints the height). The
-- set-by-tempo target (Bot.SetByTempo 1), capped by the set's reach (BotBrain.tempoTarget).
function BotBrain.fullHitY(): number
	return BotBrain.STANDING_Y
		+ Tune.get("Spike.HandUp")
		+ BotBrain.rise(BotBrain.launchVy(1, false), Tune.get("Spike.ChargeTime"))
end

-- A-116 step 2: the time a set path `setTraj` is met at height `hitY`, capped by the set: when its apex is below
-- `hitY` (Trajectory.timeAtHeight nil), the hitter meets it at its own peak (the apex height - Ball.Diameter / 2, on
-- the way down), never a made-up time.
function BotBrain.setMeetTime(setTraj: Trajectory.Trajectory, hitY: number): number
	local tHit = Trajectory.timeAtHeight(setTraj, hitY)
	if tHit then
		return tHit
	end
	local ta = Trajectory.apexTime(setTraj)
	local capped = Trajectory.positionAt(setTraj, ta).Y - Config.Ball.Diameter / 2
	return Trajectory.timeAtHeight(setTraj, capped) or ta
end

-- T-083 (shared with T-147's ape): the opponents of `team` who can close on the block spot at the net in front of
-- `point` (its Z) within `left` s (less 0.4 s to get up), after reaction `r`: grounded front-row players only.
function BotBrain.blockersFor(w: World, team: string, point: Vector3, left: number, r: number): number
	local side = BotBrain.sideSign(team)
	local blockers = 0
	local blockSpot = Vector3.new(-side * 1.5, BotBrain.STANDING_Y, point.Z)
	for _, o in w.bots do
		if o.team ~= team and not o.airborne and BotTeam.isFront(positionOf(o)) then
			if r + flatDist(o.pos, blockSpot) / speedOf(o) <= left - 0.4 then
				blockers += 1
			end
		end
	end
	return blockers
end

-- The legacy set's planned path from contact (t, p) toward `point` (full power), and the seconds from now until it
-- comes down to hitting height.
local function setArrival(
	w: World,
	t: number,
	p: Vector3,
	point: Vector3,
	side: number
): (number, Trajectory.Trajectory)
	local dir, aim = BotBrain.setAim(p, point, side)
	local setTraj = TouchMath.buildSet(w.traj, t, dir, aim, false, 1)
	return BotBrain.setMeetTime(setTraj, BotBrain.setHitY()) - w.now, setTraj
end

-- The hitter and net point for the set: the best set option by expected value (BotTeam.chooseSet), nil if none.
-- T-096 part 3 (Bot.SetByTempo 1): every (hitter, tempo of BotTeam.tempoOrder) the setter's set can reach at that
-- tempo is its own option, timed and blocker-counted on that tempo's flight; the third result is the chosen tempo's
-- look + charge (nil = the legacy set).
local function chooseSet(
	w: World,
	team: string,
	mine: { BotView },
	setter: BotView,
	t: number,
	p: Vector3,
	outOfSystem: boolean,
	jump: SetJump?
): (Vector3?, number?, TempoPlan?, number?)
	local side = BotBrain.sideSign(team)
	local passError = if outOfSystem then math.huge else flatDist(p, BotTeam.setterTarget(side))
	local options: { BotTeam.SetOption } = {}
	local points: { [number]: Vector3 } = {} -- by index in `options` (T-096 part 3 step 3: a slid pin's own point)
	local plans: { [number]: TempoPlan? } = {} -- T-096 part 3: by index in `options`
	local predictedBy: { [number]: number? } = {} -- A-178: by index in `options`, the predicted attacker
	-- T-096 part 3 step 3 (A-109): every hitter's option at its own net point, for the capped "Max" fall-back
	local raw: { { option: string, hitter: number, point: Vector3, contact: Vector3, tc: number, power: number } } =
		{}
	local byTempo = Tune.get("Bot.SetByTempo") >= 0.5
	local predicts = BotBrain.setPredictsHitterOn() -- A-178
	local r = reactionOf(w)
	-- A-085: the choice's audit (recording only; nothing here feeds back into the plan)
	local audit = w.setAudit
	if audit then
		audit.team = team
		audit.setter = setter.id
		audit.tS = t
		audit.passError = if outOfSystem then -1 else passError
		audit.options = {}
	end
	for _, h in mine do
		local opt = if h.id ~= setter.id
				and not h.busy
				and not h.airborne
			then BotTeam.attackOption(h.role, positionOf(h))
			else nil
		if opt then
			local pin = BotTeam.attackPoint(side, opt, p.Z)
			-- one candidate per tempo (T-096 part 3), or the one legacy set; `point` = its contact point (a pin may
			-- slide toward the setter, T-096 part 3 step 3), `slide` its studs
			-- T-233: `at` = the set's contact time (the block's window starts there at Bot.BlockersFromSet 1)
			local candidates: {
				{
					left: number,
					at: number,
					plan: TempoPlan?,
					point: Vector3,
					slide: number,
					path: Trajectory.Trajectory?,
				}
			} =
				{}
			local tight = BotBrain.humanHitter(h) and opt ~= "pipe" -- (a local: no refinement of `opt` below)
			if tight then
				-- T-223: a human front-row hitter's set, whatever Bot.SetByTempo says: per tempo of the option, tight to
				-- the net at the top of his hitbox and not over before his point (BotBrain.humanSet, T-238; no pin slide,
				-- the pipe unchanged)
				local face = Vector3.new(side * BotBrain.humanNetDistance(), pin.Y, pin.Z)
				local tc, contact = BotBrain.setContact(w.traj, w.now, t, p, flat(face) - flat(p), jump)
				local power = BotBrain.setPower(setter, tc)
				if byTempo then
					table.insert(raw, {
						option = opt,
						hitter = h.id,
						point = pin,
						contact = contact,
						tc = tc,
						power = power,
					})
				end
				for _, tempo in BotTeam.tempoOrder(opt, passError) do
					local plan =
						BotBrain.humanSet(w.traj, tc, contact, pin.Z, tempo, power, side, math.abs(pin.X))
					if plan then
						local point = Vector3.new(plan.target.X, pin.Y, plan.target.Z)
						table.insert(candidates, {
							left = tc + plan.flight - w.now,
							at = tc,
							plan = plan,
							point = point,
							slide = 0,
						})
					end
				end
			elseif byTempo then
				local tc, contact = BotBrain.setContact(w.traj, w.now, t, p, flat(pin) - flat(p), jump)
				local power = BotBrain.setPower(setter, tc) -- R-148: planned at the power the server builds it at
				table.insert(
					raw,
					{ option = opt, hitter = h.id, point = pin, contact = contact, tc = tc, power = power }
				)
				for _, tempo in BotTeam.tempoOrder(opt, passError) do
					-- A-116 step 2 + step 3: the full-spike hand, a pin slid toward the setter when it can't be reached
					local plan, slide = BotBrain.pinSlideTarget(contact, pin, tempo, power, opt)
					if plan then
						plan.at, plan.power = tc, power
						local point = Vector3.new(plan.target.X, pin.Y, plan.target.Z)
						table.insert(candidates, {
							left = tc + plan.flight - w.now,
							at = tc,
							plan = plan,
							point = point,
							slide = slide,
						})
					end
				end
			else
				local left, path = setArrival(w, t, p, pin, side)
				table.insert(candidates, { left = left, at = t, point = pin, slide = 0, path = path })
			end
			for _, c in candidates do
				local left = c.left
				local point = c.point
				local approach = point + Vector3.new(side * 4, 0, 0)
				local arr = arrival(w, h, approach)
				local ready = arr + Config.Bot.HitterReady <= left
				local blockers: number
				local predicted: number? = nil
				if predicts then
					-- A-178: the bot the touch-3 plan will give this set to, its blockers at its own contact and time
					local path = if c.plan then BotBrain.calledSet(w.traj, c.plan) else c.path
					local pick = if path
						then BotBrain.predictAttacker(w, mine, setter.id, path, side, t, h.id, approach)
						else nil
					if pick and path then
						predicted = pick.bot.id
						local contact = Trajectory.positionAt(path, pick.plan.tc)
						blockers = BotBrain.blockersFor(
							w,
							team,
							contact,
							BotBrain.setBlockWindow(pick.plan.tc - w.now, c.at, w.now),
							r
						)
						ready = ready or pick.bot.id ~= h.id
					else
						blockers = BotBrain.blockersFor(
							w,
							team,
							point,
							BotBrain.setBlockWindow(left, c.at, w.now),
							r
						)
						ready = false
					end
				else
					blockers =
						BotBrain.blockersFor(w, team, point, BotBrain.setBlockWindow(left, c.at, w.now), r)
				end
				local tempo = if c.plan then c.plan.tempo else nil
				table.insert(
					options,
					{ option = opt, hitter = h.id, ready = ready, blockers = blockers, tempo = tempo }
				)
				plans[#options] = c.plan
				points[#options] = point
				predictedBy[#options] = predicted
				if audit then
					table.insert(audit.options, {
						option = opt,
						hitter = h.id,
						slack = left - arr - Config.Bot.HitterReady, -- >= 0 = ready
						blockers = blockers,
						dist = flatDist(h.pos, approach),
						tempo = tempo,
						slide = if c.slide > 0 then c.slide else nil, -- T-096 part 3 step 3
						predicted = predicted, -- A-178 (nil at Bot.SetPredictsHitter 0)
					})
				end
			end
		end
	end
	local best = BotTeam.chooseSet(options, passError)
	if audit then
		audit.option = if best then best.option else nil
		audit.hitter = if best then best.hitter else nil
		audit.tempo = if best then best.tempo else nil
	end
	if not best then
		-- T-096 part 3 step 3 (A-109): with the flag on, no option reachable and ready = the best-valued option's point
		-- gets the best player set the setter can make (BotBrain.maxSet, tempo "Max"), never the uncapped legacy set
		if byTempo then
			local pick, pickValue = nil, -math.huge
			for _, o in raw do
				local v = BotTeam.setValue(
					{ option = o.option, hitter = o.hitter, ready = true, blockers = 0 },
					passError
				)
				if v and v > pickValue then
					pick, pickValue = o, v
				end
			end
			if pick then
				local plan = BotBrain.maxSet(pick.contact, pick.point, pick.power)
				if plan then
					plan.at, plan.power = pick.tc, pick.power
					if audit then
						audit.option, audit.hitter, audit.tempo = pick.option, pick.hitter, plan.tempo
					end
					return pick.point, pick.hitter, plan, nil
				end
			end
		end
		return nil, nil, nil, nil
	end
	local plan: TempoPlan? = nil
	local point: Vector3? = nil
	for i, o in options do
		if o == best then
			plan, point = plans[i], points[i]
			if audit then
				audit.predicted = predictedBy[i] -- A-178 (nil at Bot.SetPredictsHitter 0)
			end
		end
	end
	if audit and plan then
		local pin = BotTeam.attackPoint(side, best.option, p.Z)
		local slide = math.abs((point :: Vector3).Z - pin.Z)
		audit.slide = if slide > 1e-6 then slide else nil -- T-096 part 3 step 3
	end
	return point, best.hitter, plan, BotTeam.setValue(best, passError) -- T-137: the choice's value
end

-- T-147: bot apes (Bot.Ape). ------------------------------------------------------------------------------------

-- The value of an ape: Bot.ApeValue x its spike quality (BotBrain.attackQuality, 1 = a full spike) - Bot.BlockerCost x
-- the blockers who can close on its contact in time (BotBrain.blockersFor): a set option's own terms (BotTeam.setValue).
-- T-158 step 2: AttackValue.ape (that formula at Bot.AttackCal 0, the fitted kill share at 1).
function BotBrain.apeValue(quality: number, blockers: number): number
	return AttackValue.ape(quality, blockers)
end

-- Whether an ape of value `apeV` is taken over the best set of value `setV` (nil = no set option: the fall-back set,
-- worth 0): the set's value less Bot.ApeTouchDiscount (its extra touch gives the defence one more read), beaten by at
-- least Bot.ApeMargin.
function BotBrain.apeWins(apeV: number, setV: number?): boolean
	return apeV >= (setV or 0) - Tune.get("Bot.ApeTouchDiscount") + Tune.get("Bot.ApeMargin")
end

export type ApePick = { bot: BotView, plan: AttackPlan, value: number, contact: Vector3, blockers: number }

-- A-148: the lowest ball height a spike contact can meet: planAttack's contact is on a jump's rising branch at least
-- minTau after take-off (attackMinTau: 0.12 s standing; the spike charge time only on a fullSpike retry) or within
-- 1.2 studs of its apex (contactTau), for any charge (CHARGES) standing or running; plus the hand (Spike.HandUp) over
-- the standing root (STANDING_Y). A ball under it can't be spiked, whoever jumps.
function BotBrain.lowestSpikeContactY(): number
	local low = math.huge
	for _, running in { false, true } do
		local ctx = attackCtx(running)
		local minTau = attackMinTau(running, false)
		for _, jump in ctx.jumps do
			local rise = jump.apexRise - 1.2
			if minTau < jump.ta then
				rise = math.min(rise, JumpMath.riseAfter(jump.vy0, minTau, BotBrain.G, ctx.w, ctx.c))
			end
			low = math.min(low, rise)
		end
	end
	return BotBrain.STANDING_Y + Tune.get("Spike.HandUp") + low
end

-- Mutation hook (tests only): the T-147 step 1 window (opens when the ball is within 6 studs of the net, any height).
BotBrain._apeOldWindowForTests = false
-- Mutation hook (tests only): apeChoice ignores Bot.ApeMaxBlockers (the pre-A-150 step 3 ape).
BotBrain._apeNoCapForTests = false

-- T-147 / A-148: the first time on `traj` in [from, untilT) (BotBrain.ATTACK_STEP grid) when the ball is a contact an
-- ape may take: over our court (X sign `side`), at most Bot.ApeNetDist studs from the net, and at or above the lowest
-- spike contact (BotBrain.lowestSpikeContactY). nil = no such point (a deep pass, a low one, or one that crosses over).
function BotBrain.apeWindow(traj: Trajectory.Trajectory, from: number, untilT: number, side: number): number?
	local old = BotBrain._apeOldWindowForTests
	local dist = if old then 6 else Tune.get("Bot.ApeNetDist")
	local low = if old then -math.huge else BotBrain.lowestSpikeContactY()
	local t = from
	while t < untilT do
		local p = Trajectory.positionAt(traj, t)
		if p.X * side >= 0 and math.abs(p.X) <= dist and p.Y >= low then
			return t
		end
		t += BotBrain.ATTACK_STEP
	end
	return nil
end

-- T-147: the best ape on the pass `w.traj` (touch 2) among `candidates` (bots only, never a human): each one's attack
-- plan is the touch-3 planner's (BotBrain.planAttackChoice: real approach, real charge, the same reach and stamina
-- rules) with its contact grid starting at the pass's ape window (BotBrain.apeWindow, plus the plan's grid offset
-- `offset`), valued by BotBrain.apeValue from what the planner can see (the hitter's plan and the opponents' grounded
-- front row). The best value first (then the earlier contact, then the lower id); a pick needs at least one open cell
-- (BotBrain.anyOpenCell at margin 0 against the opponents' defenders), else the next; A-148: a plan whose contact is
-- more than Bot.ApeNetDist studs from the net is no ape; A-150 step 3: nor is one more than Bot.ApeMaxBlockers blockers
-- can close on in time. nil = no bot can ape.
function BotBrain.apeChoice(
	w: World,
	team: string,
	candidates: { BotView },
	untilT: number,
	offset: number?
): ApePick?
	local side = BotBrain.sideSign(team)
	local facing = BotBrain.netFacing(side)
	local r = reactionOf(w)
	-- planAttack's first contact is now + reaction + 0.2 + phase (scanAttack)
	local first = w.now + BotLimits.reaction() + 0.2
	local window = BotBrain.apeWindow(w.traj, first, untilT, side)
	if window == nil then
		return nil
	end
	local limit = Tune.get("Bot.ApeNetDist")
	local maxBlockers = if BotBrain._apeNoCapForTests then math.huge else Tune.get("Bot.ApeMaxBlockers")
	local phase = window - first + (offset or 0)
	local picks: { ApePick } = {}
	for _, b in candidates do
		if not b.human then
			local a = BotBrain.planAttackChoice(b, w.traj, w.now, untilT, facing, phase)
			local contact = if a then Trajectory.positionAt(w.traj, a.tc) else nil
			-- A-148: Bot.ApeNetDist limits the contact itself (a pass moving away from the net may leave it later)
			if a and contact and (BotBrain._apeOldWindowForTests or math.abs(contact.X) <= limit) then
				local blockers = BotBrain.blockersFor(w, team, contact, a.tc - w.now, r)
				-- A-150 step 3: an ape only where at most Bot.ApeMaxBlockers can close in time
				if blockers <= maxBlockers then
					table.insert(picks, {
						bot = b,
						plan = a,
						value = BotBrain.apeValue(BotBrain.attackQuality(a), blockers),
						contact = contact,
						blockers = blockers,
					})
				end
			end
		end
	end
	table.sort(picks, function(x, y)
		if x.value ~= y.value then
			return x.value > y.value
		elseif x.plan.tc ~= y.plan.tc then
			return x.plan.tc < y.plan.tc
		end
		return x.bot.id < y.bot.id
	end)
	if #picks == 0 then
		return nil
	end
	local defenders = BotBrain.defenders(w.bots, if team == "A" then "B" else "A", r)
	for _, pk in picks do
		if BotBrain.anyOpenCell(pk.contact, BotBrain.attackQuality(pk.plan), side, defenders, 0) then
			return pk
		end
	end
	return nil
end

-- T-137: bot jump sets. -------------------------------------------------------------------------------------------

-- A jump set the setter can make on the pass: a standing jump of `charge` (the player's own launch, BotBrain.launchVy)
-- from `spot` (under the ball, where the falling ball is at the jumping set box's centre at `t`: `p`) taking off at
-- `jumpAt`, so the root is at the jump's apex at the set's press (t - 0.03, setTask): the ball is in the box then and
-- the Set fires at the apex. `chargeFrom` = when the standing charge starts (jumpAt - charge x Jump.ChargeTime;
-- the body must be on the spot then), `cost` = the stamina the jump + charge + set take.
export type JumpSetCandidate = {
	charge: number,
	vy0: number,
	jumpAt: number,
	chargeFrom: number,
	t: number,
	p: Vector3,
	spot: Vector3,
	move: number,
	cost: number,
}

BotBrain.JUMP_SET_CHARGES = { 0, 0.5, 1 }

-- The stamina a jump set of `charge` costs: the jump, its charge and the set (GDD 3.2 / 3.3; T-253 part B slice 3: the
-- jump is 9 + its charge bonus).
function BotBrain.jumpSetCost(charge: number): number
	return BotBrain.jumpCost(charge) + Config.Stamina.SetCost
end

-- Every jump set (BotBrain.JUMP_SET_CHARGES) `setter` can make on `traj` before `untilT`: the ball falls through the
-- jumping box's centre over its own court after the reaction, the spot keeps the net wall's body clear, the setter
-- gets there (BotBrain.motion, with its reaction) by chargeFrom, its move is within Bot.JumpSetMaxMove and the jump +
-- set leave Bot.JumpSetReserve stamina. Highest contact first. A pass too low for a jump has none.
-- R-165: `why` (optional, recording only) counts each charge turned down by its first failing rule (JumpSetTally).
function BotBrain.jumpSetCandidates(
	w: World,
	setter: BotView,
	traj: Trajectory.Trajectory,
	untilT: number,
	side: number,
	why: { [string]: number }?
): { JumpSetCandidate }
	local out: { JumpSetCandidate } = {}
	local function no(reason: string)
		if why then
			why[reason] = (why[reason] or 0) + 1
		end
	end
	local boxUp = Tune.get("Set.BoxUp")
	local chargeTime = Tune.get("Jump.ChargeTime")
	for i = #BotBrain.JUMP_SET_CHARGES, 1, -1 do
		local charge = BotBrain.JUMP_SET_CHARGES[i]
		local cost = BotBrain.jumpSetCost(charge)
		if setter.stamina - cost < Tune.get("Bot.JumpSetReserve") then
			no("stamina")
			continue
		end
		local vy0 = BotBrain.launchVy(charge, false)
		local ta = BotBrain.apexTime(vy0)
		local y = BotBrain.STANDING_Y + BotBrain.rise(vy0, ta) + boxUp
		local t, p = descendingAt(traj, y, w.now, untilT, side)
		if t == nil or p == nil then
			no("time")
			continue
		end
		local spot = Vector3.new(p.X, BotBrain.STANDING_Y, p.Z)
		if spot.X * side < BotBrain.NET_CLEAR then
			no("net")
			continue
		end
		local move = flatDist(setter.pos, spot)
		local jumpAt = t - 0.03 - ta
		local chargeFrom = jumpAt - charge * chargeTime
		if move > Tune.get("Bot.JumpSetMaxMove") then
			no("move")
			continue
		end
		if not reachW(w, setter, spot, chargeFrom - 0.05) then
			no("reach")
			continue
		end
		table.insert(out, {
			charge = charge,
			vy0 = vy0,
			jumpAt = jumpAt,
			chargeFrom = chargeFrom,
			t = t,
			p = p,
			spot = spot,
			move = move,
			cost = cost,
		})
	end
	return out
end

-- One set the setter could make, as jumpSetPick scores it: contact time `t` and height `y`, `drift` = the contact's
-- flat distance off the setter target, `value` = the set choice's value there (BotTeam.setValue of the chosen option;
-- a called set: the called tempo's rank, nil = nothing reachable), `passOff` = the standing contact off the setter
-- target (math.huge out of system), `jump` = a jump candidate (nil = the standing set).
export type SetPick = {
	t: number,
	y: number,
	drift: number,
	value: number?,
	passOff: number,
	jump: JumpSetCandidate?,
}

-- T-137 rule 1: the better of the standing set `stand` and the jump sets `jumps` (highest contact first): a jump set is
-- taken only on a pass within Bot.JumpSetMaxPassOff of the setter target, when it contacts earlier and higher than
-- the standing set, keeps the choice's value (a reachable called tempo at least as good; nothing lost when the stand
-- has none), and drifts at most Bot.JumpSetDriftSlack further off the setter target. The stamina / move / low-pass
-- limits are jumpSetCandidates'. Among those that pass, the highest contact. Returns the pick (`stand` when none).
-- R-165: `why` (optional, recording only) counts each jump turned down by its first failing rule (JumpSetTally).
function BotBrain.jumpSetPick(stand: SetPick, jumps: { SetPick }, why: { [string]: number }?): SetPick
	local function no(reason: string)
		if why then
			why[reason] = (why[reason] or 0) + 1
		end
	end
	if stand.passOff >= Tune.get("Bot.JumpSetMaxPassOff") then
		no("passOff")
		return stand
	end
	local best = stand
	for _, j in jumps do
		local keeps = stand.value == nil or (j.value ~= nil and j.value >= (stand.value :: number) - 1e-9)
		if j.jump == nil then
			continue
		elseif not keeps then
			no("value")
		elseif j.t >= stand.t then
			no("later")
		elseif j.y <= stand.y then
			no("lower")
		elseif j.drift > stand.drift + Tune.get("Bot.JumpSetDriftSlack") then
			no("drift")
		elseif j.y <= best.y then
			no("higher")
		else
			best = j
		end
	end
	return best
end

-- A Set task becomes a jump set: on `spot` before the charge starts, a standing jump of the candidate's charge at its
-- take-off (BotDriver brakes it there, as a standing attack), the press stays the set's.
function BotBrain.jumpSetTask(task: Task, c: JumpSetCandidate)
	task.goal = c.spot
	task.goalAt = math.min(task.goalAt, c.chargeFrom - 0.05)
	task.jumpAt = c.jumpAt
	task.jumpCharge = c.charge
	task.running = false
	task.jumpSet = true
end

-- Whether a task holds the bump stance at game time `g`: a receive press (receive / free ball / T-090 backup) from its
-- stanceFrom on.
function BotBrain.inStance(task: Task, g: number): boolean
	return task.pressKind == "Receive" and task.stanceFrom ~= nil and g >= (task.stanceFrom :: number)
end

-- R-074 (was T-090 spec 3): the backup helper, only when it is worth it (BotBrain.backupWorth). It is the fastest
-- feasible bidder the caller doesn't exclude (never the owner, a dive bid or a human; on a set, nobody with an attack
-- option this play). It stands Bot.BackupSide beside where the ball is at its decision time and presses only then
-- (R-065): the owner's planned press + 2 x Bot.VirtualLatency + one frame, the earliest the owner's touch could be
-- visible to it. A touch it has seen replans the team (a new trajectory), so it never presses after one and is never
-- `stale`. If its box (the owner's kind, else the receive box) won't meet the ball in its press window from then, it
-- holds the spot without a press: cover for a deflection.
function BotBrain.backupWorth(slack: number, offTarget: number?, ownerHuman: boolean): boolean
	return ownerHuman
		or slack < Tune.get("Bot.BackupSlack")
		or (offTarget ~= nil and offTarget > Tune.get("Bot.BackupOffTarget"))
end

-- R-069 fix 2 / A-062 (Bot.Reflex 2): whether a backup placed with press kind `kind` (nil = cover only, or no spot)
-- tries the backup dive. Never behind a human owner (A-202 / A-047: the human's ball is his).
function BotBrain.backupDives(kind: string?, ownerHuman: boolean): boolean
	return kind == nil and BotBrain.reflexMode() >= 2 and not ownerHuman
end

function BotBrain.backupDecideAt(ownerPress: number): number
	return ownerPress + 2 * BotLimits.get("VirtualLatency") + 1 / 60
end

-- Bot.BackupSide beside the ball's flat position `ball` across `facing` (the owner's), on the side of `from`.
function BotBrain.backupSpot(ball: Vector3, facing: Vector3, from: Vector3): Vector3
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	local across = Vector3.new(-f.Z, 0, f.X) -- along the receive box's width
	local s = if (flat(from) - flat(ball)):Dot(across) >= 0 then 1 else -1
	local q = flat(ball) + across * (s * Config.Bot.BackupSide)
	return Vector3.new(q.X, BotBrain.STANDING_Y, q.Z)
end

-- Whether a "Set" / "Receive" box of a root standing on `spot` facing `facing` meets the ball in the press window
-- [from, from + BufferTime] (frame steps, until the ball reaches the floor).
function BotBrain.backupMeets(
	traj: Trajectory.Trajectory,
	kind: string,
	spot: Vector3,
	facing: Vector3,
	from: number
): boolean
	local buffer = if kind == "Set" then Tune.get("Set.BufferTime") else Tune.get("Receive.BufferTime") -- T-249: Tune (was Config)
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	local root = CFrame.new(spot, spot + f)
	local step = 1 / 60
	local floorY = BallSim.floorContactY()
	local a = Trajectory.positionAt(traj, from)
	if a.Y < floorY then
		return false
	end
	for i = 1, math.ceil(buffer / step - 1e-9) do
		local b = Trajectory.positionAt(traj, from + i * step)
		-- R-063 fix 1: the ball lands at the floor contact height (not at its radius); the last piece stops there, so
		-- a box met only after the landing doesn't count (it was a no_ball press on the landing frame)
		local landed = b.Y < floorY
		if landed then
			b = a:Lerp(b, (a.Y - floorY) / (a.Y - b.Y))
		end
		local hit = if kind == "Set"
			then TouchMath.setSweepHit(a, b, root, 1, 0)
			else TouchMath.receiveSweepHit(a, b, root, 1, 0)
		if hit then
			return true
		end
		if landed then
			return false
		end
		a = b
	end
	return false
end

-- Where the backup stands and what it presses: Bot.BackupSide beside the ball at `decideAt` (BotBrain.backupSpot),
-- shifted along the box's facing by up to 3 studs (nearest first) until its box ("Set" first on a set, else
-- "Receive", facing `target` like receiveTask) meets the ball in the press window from `decideAt`. None meets → the
-- unshifted spot as cover (kind nil). nil = no reachable spot (`reaches`).
local SHIFTS = { 0, -0.5, 0.5, -1, 1, -1.5, 1.5, -2, 2, -2.5, 2.5, -3, 3 }
function BotBrain.backupPlace(
	traj: Trajectory.Trajectory,
	ball: Vector3,
	ownerFacing: Vector3,
	target: Vector3,
	from: Vector3,
	decideAt: number,
	set: boolean,
	reaches: (Vector3) -> boolean
): (Vector3?, string?)
	local base = BotBrain.backupSpot(ball, ownerFacing, from)
	local kinds: { string } = if set then { "Set", "Receive" } else { "Receive" }
	for _, kind in kinds do
		for _, d in SHIFTS do
			local f = if kind == "Set"
				then ownerFacing
				else (TouchMath.flatUnit(flat(target) - flat(base)) or ownerFacing)
			local spot = base + (TouchMath.flatUnit(f) or Vector3.xAxis) * d
			local facing = if kind == "Set"
				then ownerFacing
				else (TouchMath.flatUnit(flat(target) - flat(spot)) or ownerFacing)
			if reaches(spot) and BotBrain.backupMeets(traj, kind, spot, facing, decideAt) then
				return spot, kind
			end
		end
	end
	if reaches(base) then
		return base, nil
	end
	return nil, nil
end

function backup(
	w: World,
	candidates: { BotView },
	bids: { BotTeam.Bid },
	dives: { [number]: Task },
	ownerId: number,
	t: number,
	own: Task,
	target: Vector3,
	tasks: { [number]: Task },
	set: boolean,
	exclude: (BotView) -> boolean
)
	local byId: { [number]: BotView } = {}
	for _, x in candidates do
		byId[x.id] = x
	end
	local order: { BotTeam.Bid } = {}
	for _, bid in bids do
		local x = byId[bid.id]
		if
			x
			and bid.id ~= ownerId
			and not dives[bid.id]
			and bid.cost <= bid.deadline
			and not x.human
			and not exclude(x)
		then
			table.insert(order, bid)
		end
	end
	table.sort(order, function(a, b)
		return a.cost < b.cost or (a.cost == b.cost and a.id < b.id)
	end)
	local decideAt = BotBrain.backupDecideAt(own.pressAt or t)
	local ball = Trajectory.positionAt(w.traj, decideAt)
	local ownerView = byId[ownerId]
	local ownerHuman = ownerView ~= nil and ownerView.human == true
	for _, bid in order do
		local b = byId[bid.id]
		local spot, kind = BotBrain.backupPlace(
			w.traj,
			ball,
			own.facing,
			target,
			b.pos,
			decideAt,
			set,
			function(q)
				return reachW(w, b, q, decideAt - 0.1)
			end
		)
		-- R-069 fix 2 / A-062 (Bot.Reflex 2): a backup with no press (cover only, or no reachable spot) dives instead
		-- when a searched dive from its decision time on plays the ball (BotBrain.backupDive). Its dive starts no
		-- earlier than decideAt, so a touch it has seen replans the team first: it dives only on a visibly missed ball.
		-- A-202: never behind a human owner (BotBrain.backupDives)
		local bdive = if BotBrain.backupDives(kind, ownerHuman)
			then BotBrain.backupDive(w, b, w.traj, decideAt)
			else nil
		if bdive then
			tasks[b.id] = bdive
			return
		end
		if spot then
			local task = receiveTask(w, b, decideAt, spot, target, "backup")
			task.pressAt = decideAt
			if kind == "Set" then
				task.pressKind = "Set"
				task.aim = own.aim
				task.facing = own.facing
				task.charge = nil
				task.stanceFrom = nil
			elseif kind == "Receive" then
				task.stanceFrom = decideAt - BotBrain.BACKUP_STANCE -- it runs farther than the owner: a late stance
			else
				task.pressKind = nil
				task.pressAt = nil
				task.aim = nil
				task.charge = nil
				task.stanceFrom = nil
			end
			tasks[b.id] = task
			return
		end
	end
end

-- Assign -----------------------------------------------------------------------------------------------------------

-- New tasks for `team` (one call per new trajectory). `stillpointReady(id)` = the bot's Stillpoint is off cooldown.
--
-- T-083: every bot gets a base spot for the phase first (6v6: receive W / defence perimeter / transition approach /
-- cover; smaller teams: T-081's base spots). One owner per ball by ball calling (BotTeam.call): the earliest legal
-- contact (run, or dive + Bot.DivePenalty), ties by role priority; on touch 2 the setter has absolute priority unless
-- it can't get there (then "out of system": the fastest other bot sets high to the outside).
-- R-070: the tasks that play the ball (an owner's intercept; a T-090 commit run counts: it was sent to play it).
function BotBrain.ownsBall(task: Task?): boolean
	if task == nil then
		return false
	end
	local k = task.kind
	return k == "receive" or k == "free" or k == "dive" or k == "predive" or task.defence == "commit"
end

-- R-070: a kept dive (planned on a read / an earlier path) retimed to the new path `traj`: the same start (its goal),
-- aimed at the path's descent through height 1.6 (diveTask's point), with the lunge fraction that makes the box
-- (DiveMath.lungeOffset + Dive.BoxForward) reach that point (0..100 % of Dive.Duration: the box is live from the
-- dive start, DiveMath.inHitWindow; beyond the full lunge it meets the ball at the lunge's end). nil when that point is gone (before `now`, after `untilT`) or the dive would start before
-- `now`. A copy of the old task (same kind, defence and goal).
function BotBrain.retimeDive(old: Task, traj: Trajectory.Trajectory, now: number, untilT: number): Task?
	local t = Trajectory.timeAtHeight(traj, 1.6)
	if not t or t <= now or t >= untilT then
		return nil
	end
	local p = Trajectory.positionAt(traj, t)
	local dir = TouchMath.flatUnit(flat(p) - flat(old.goal))
	if not dir then
		return nil
	end
	local dur = Tune.get("Dive.Duration")
	local need = flatDist(old.goal, p) - Tune.get("Dive.BoxForward")
	local into = (1 - math.sqrt(1 - math.clamp(need / Tune.get("Dive.Distance"), 0, 1))) * dur
	local diveAt = t - into
	if diveAt <= now then
		return nil
	end
	local re = table.clone(old)
	re.diveAt = diveAt
	re.goalAt = diveAt
	re.facing = dir
	re.diveDir = dir
	return re
end

-- R-070 fix 1: a live intercept is sticky. Called when the call on a new trajectory found no owner (nobody can
-- make the planner's exact intercept): a candidate whose task before this plan (w.prev) played the ball and still
-- covers the new path (BotTeam.taskCovers, the audit's test) keeps playing it instead of going back to base / block /
-- transition. A dive still to come (diveAt after now) is kept, retimed to the new path (BotBrain.retimeDive); a run
-- or receive becomes a receive at the new path's intercept (tR, pR) toward `target`. One bot at most: the one
-- nearest the intercept (or its old goal). With an owner from the call, the old task is handed off (not sticky).
function BotBrain.stickyIntercept(
	w: World,
	candidates: { BotView },
	tR: number?,
	pR: Vector3?,
	target: Vector3,
	tasks: { [number]: Task }
): BotView?
	local prev = w.prev
	if prev == nil then
		return nil
	end
	local flight = BotBrain.planEnd(w.plan) - w.traj.t0
	local best: BotView?, bestD = nil, math.huge
	for _, b in candidates do
		local old = prev[b.id]
		if old and BotBrain.ownsBall(old) then
			local dive = old.kind == "dive" or old.kind == "predive" or old.diveAt ~= nil
			local live = if dive then old.diveAt ~= nil and (old.diveAt :: number) > w.now else pR ~= nil
			if live and BotTeam.taskCovers(old.goal, dive, w.traj, flight) then
				local d = flatDist(b.pos, pR or old.goal)
				if d < bestD then
					best, bestD = b, d
				end
			end
		end
	end
	if best == nil then
		return nil
	end
	local old = prev[best.id]
	if old.kind == "dive" or old.kind == "predive" or old.diveAt ~= nil then
		local re = BotBrain.retimeDive(old, w.traj, w.now, BotBrain.planEnd(w.plan))
		if re then
			tasks[best.id] = re
		end
	else
		tasks[best.id] = receiveTask(w, best, tR :: number, pR :: Vector3, target, "receive")
	end
	return best
end

-- R-069 fix 5 (Bot.CallPrevOwner 1): the ball's owner before this plan, for BotTeam.call's re-bid hysteresis (a
-- previous owner keeps the ball unless it is late by more than Bot.HandOff). It is the bidder whose task before this
-- plan (w.prev) played the ball (BotBrain.ownsBall; on touch 2 a "set" task too). A backup ("backup") never counts.
-- Two such bidders (two commit runs): the cheaper bid, then the lower id. nil = flag 0, no w.prev, or none.
function BotBrain.prevOwnerOf(prev: { [number]: Task }?, bids: { BotTeam.Bid }, touchNo: number): number?
	if prev == nil or Tune.get("Bot.CallPrevOwner") < 0.5 then
		return nil
	end
	local best: BotTeam.Bid? = nil
	for _, b in bids do
		local old = prev[b.id]
		if old and (BotBrain.ownsBall(old) or (touchNo == 2 and old.kind == "set")) then
			local p = best
			if p == nil or b.cost < p.cost or (b.cost == p.cost and b.id < p.id) then
				best = b
			end
		end
	end
	return if best then best.id else nil
end

-- R-069 fix 4 (Bot.CoverHold 1): committed cover holds through the dig. `phase` = the transition tasks this plan's
-- setPhase gave; a member whose task is still that one (no owner / backup / sticky task since) and whose task before
-- this plan (`prev`) was a take-off commit run (a "base" task with defence "commit" or "tip", commitDefence) keeps the
-- run. A pre-dive is never held (it is the replan's / T-099's). Returns the ids held, sorted. Flag 0 / no prev = none.
function BotBrain.holdCover(
	prev: { [number]: Task }?,
	tasks: { [number]: Task },
	phase: { [number]: Task }
): { number }
	local held: { number } = {}
	if prev == nil or Tune.get("Bot.CoverHold") < 0.5 then
		return held
	end
	for id, t in phase do
		local old = prev[id]
		if
			tasks[id] == t
			and old ~= nil
			and old.kind == "base"
			and (old.defence == "commit" or old.defence == "tip")
		then
			tasks[id] = old
			table.insert(held, id)
		end
	end
	table.sort(held)
	return held
end

-- R-069 fix 2 (Bot.Reflex 1): the reflex press -------------------------------------------------------------------
-- A ball nobody on the team has called (BotTeam.call gave no owner, or the plan is old) can still fly through a free
-- bot's receive box. Each frame, a free bot whose box the live ball enters within Bot.ReflexHorizon presses for it,
-- standing where it is (BotDriver.reflex): the human's "they don't even try". It never takes a teammate's ball: any
-- teammate with a ball task (REFLEX_CLAIMS), a live press or a dive is a posted claim, and the game adds a human's.

-- The task kinds that claim the live ball for the team (a teammate holding one = no reflex on this team).
BotBrain.REFLEX_CLAIMS = {
	receive = true,
	free = true,
	dive = true,
	predive = true,
	set = true,
	attack = true,
	backup = true,
} :: { [string]: boolean }

function BotBrain.reflexOn(): boolean
	return Tune.get("Bot.Reflex") >= 0.5
end

-- Bot.Reflex's mode: 0 = off; 1 = the reflex press; 2 = 1 + A-062's backup dive (BotBrain.backupDive in `backup`).
function BotBrain.reflexMode(): number
	local v = Tune.get("Bot.Reflex")
	return if v >= 1.5 then 2 elseif v >= 0.5 then 1 else 0
end

-- A-062 (Bot.Reflex 2): the backup's late play on a visibly missed owner touch is a dive toward where the ball will
-- be (R-063's dive search, BotBrain.diveOptions from `decideAt` = BotBrain.backupDecideAt(owner's press): no dive
-- starts before the owner's touch could be seen). A "backup" task (never the ball's owner: BotBrain.ownsBall) that
-- runs to the dive's start by the press and dives (diveTask's shape, the difficulty's frame noise on the press).
-- nil = no searched dive plays the ball from then. Also the option it came from (A-202's runtime trigger tests a human's
-- claim at its ball point).
function BotBrain.backupDive(
	w: World,
	b: BotView,
	traj: Trajectory.Trajectory,
	decideAt: number
): (Task?, DiveOption?)
	local o = BotBrain.bestDive(BotBrain.diveOptions(w, b, traj, math.huge, decideAt))
	if not o then
		return nil, nil
	end
	return {
		kind = "backup",
		goal = Vector3.new(o.start.X, BotBrain.STANDING_Y, o.start.Z),
		goalAt = o.diveAt,
		facing = o.dir,
		diveAt = math.max(o.diveAt + noise(w), decideAt), -- the noise never moves it before the decision
		diveDir = o.dir,
	},
		o
end

-- Whether a body's task claims the live ball (REFLEX_CLAIMS kind).
function BotBrain.reflexClaims(task: Task?): boolean
	return task ~= nil and BotBrain.REFLEX_CLAIMS[task.kind] == true
end

-- Whether bot `id` of `team` may play the live ball (touch `kind`, by the rally state `rally`) by the rules, and if so
-- the team's touch number it would be (1..3). A serve toss is nobody's; the serving team never plays its own live
-- serve; on a ball we already hold, the last toucher never plays it again (unless it was a block or 1v1) and a 4th
-- touch is never taken.
function BotBrain.reflexTouchNo(
	rally: {
		possession: string?,
		touches: number,
		lastToucher: number?,
		lastWasBlock: boolean,
		servingTeam: string?,
		serveLive: boolean,
	},
	team: string,
	id: number,
	kind: string?,
	oneVsOne: boolean
): number?
	if kind == nil or kind == "Toss" or kind == "JumpToss" then
		return nil
	end
	if rally.serveLive and rally.servingTeam == team then
		return nil
	end
	if rally.possession ~= team then
		return 1
	end
	if not oneVsOne and rally.lastToucher == id and not rally.lastWasBlock then
		return nil
	end
	local n = rally.touches + 1
	return if n <= Config.Rules.MaxTouches then n else nil
end

-- The first time in [from, untilT] (and the ball point then) the ball on `traj` enters the receive box of a root
-- standing at `pos` facing `facing` (TouchMath.receiveSweepFraction, client tolerance 0, Zone `mult`), stepping the
-- path in `step` s pieces. nil = it doesn't.
function BotBrain.reflexEntry(
	traj: Trajectory.Trajectory,
	pos: Vector3,
	facing: Vector3,
	from: number,
	untilT: number,
	step: number,
	mult: number
): (number?, Vector3?)
	if untilT <= from or step <= 0 then
		return nil, nil
	end
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	local root = CFrame.lookAt(pos, pos + f)
	local a = from
	local pa = Trajectory.positionAt(traj, a)
	while a < untilT do
		local b = math.min(a + step, untilT)
		local pb = Trajectory.positionAt(traj, b)
		local frac = TouchMath.receiveSweepFraction(pa, pb, root, mult, 0)
		if frac then
			local t = TouchMath.entryTime(a, b, frac)
			return t, Trajectory.positionAt(traj, t)
		end
		a, pa = b, pb
	end
	return nil, nil
end

-- Where a reflex receive passes to: touch 1 toward the setter, touch 2 high in front of our net (the plan's attack
-- spot, side x 4, at the middle), touch 3 (and 2 with a team of one) deep over the net into the other court.
function BotBrain.reflexTarget(side: number, touchNo: number, teamSize: number): Vector3
	if touchNo >= 3 or (touchNo == 2 and teamSize == 1) then
		return Vector3.new(-side * 30, BotBrain.STANDING_Y, 0)
	end
	if touchNo == 1 then
		return if teamSize == 6 then BotTeam.setterTarget(side) else BotBrain.setterSpot(side)
	end
	return Vector3.new(side * 4, BotBrain.STANDING_Y, 0)
end

-- The reflex's task: stand at `pos` (no turn: the box that measured the entry stays where it is), the bump stance
-- from now, the press at the entry - 0.05 (not before now), the pass to `target` with the plan's pitch / charge rule
-- (no aim noise: a reflex uses no RNG). `reflex` marks it for the logs.
function BotBrain.reflexTask(
	pos: Vector3,
	facing: Vector3,
	g: number,
	entry: number,
	p: Vector3,
	target: Vector3
): Task
	local f = TouchMath.flatUnit(facing) or Vector3.xAxis
	local dir = TouchMath.flatUnit(flat(target) - flat(p)) or f
	local pitch, charge = pitchFor(
		flatDist(target, p),
		Tune.get("Receive.ShortDistance"),
		Tune.get("Receive.LongDistance"),
		Tune.get("Receive.DistanceAtZeroCharge")
	)
	return {
		kind = "receive",
		goal = Vector3.new(pos.X, BotBrain.STANDING_Y, pos.Z),
		goalAt = g,
		facing = f,
		pressKind = "Receive",
		pressAt = math.max(g, entry - 0.05),
		aim = BotBrain.pitched(dir, math.clamp(pitch, 0, 90)),
		charge = charge,
		stanceFrom = g,
		reflex = true,
	}
end

-- A bot's receive intercept for the team plan, cost = arrival (reaction + travel + the empty-sprint penalty).
-- Bot.ReceiveIntercept 1 = the box-aware earliest sample (BotBrain.receiveIntercept); 0 = the old exact point: the
-- root under the ball's descent (tR, pR) through standing height + 0.2.
function interceptFor(
	w: World,
	b: BotView,
	traj: Trajectory.Trajectory,
	untilT: number,
	side: number,
	target: Vector3,
	tR: number?,
	pR: Vector3?
): Intercept?
	if Tune.get("Bot.ReceiveIntercept") >= 0.5 then
		return BotBrain.receiveIntercept(traj, b.pos, w.now, untilT, side, target, function(root)
			return arrival(w, b, root)
		end)
	end
	if tR == nil or pR == nil then
		return nil
	end
	local cost = arrival(w, b, pR)
	if cost > tR - 0.1 - w.now then
		return nil
	end
	return { t = tR, ball = pR, root = Vector3.new(pR.X, BotBrain.STANDING_Y, pR.Z), cost = cost }
end

local function assignTasks(w: World, team: string, stillpointReady: (number) -> boolean): { [number]: Task }
	local tasks: { [number]: Task } = {}
	local mine: { BotView } = {}
	for _, b in w.bots do
		if b.team == team then
			table.insert(mine, b)
		end
	end
	local n = #mine
	local six = n == 6
	local side = BotBrain.sideSign(team)
	local function setPhase(phase: string)
		local spots = if six then BotBrain.phaseSpots(mine, phase) else nil
		for _, b in mine do
			tasks[b.id] = if spots then baseTaskAt(spots[b.id], side, w.now) else baseTask(b, n, w.now)
		end
	end
	local rally, plan, traj = w.rally, w.plan, w.traj
	if w.kind == "Toss" or w.kind == "JumpToss" then
		setPhase(if rally.servingTeam == team then "defence" else "receive")
		return tasks
	end
	setPhase("defence")
	if plan.faultTime then
		return tasks
	end
	local untilT = BotBrain.planEnd(plan)
	local landSide = if plan.landPos.X < 0 then -1 else 1
	if plan.netTime then
		landSide = if traj.p0.X < 0 then -1 else 1 -- it bounces back off the net
	end

	-- A-088 item 2: the attack grid's draw, one per plan that plans an attack (touch 3's plan; the setter-call rule's
	-- called attack at the pass, flag 1 only).
	local function gridOffset(): number
		return BotBrain.attackGridOffset(w.rng, w.attackPhase)
	end

	-- 6v6: the others form a cup around our attacker's net point.
	local function cover(point: Vector3, except: number)
		if not six then
			return
		end
		local spots = BotTeam.coverSpots(side, point)
		local i = 0
		for _, b in nearestFirst(mine, point) do
			if b.id ~= except and tasks[b.id].kind == "base" and i < #spots then
				i += 1
				tasks[b.id] = baseTaskAt(spots[i], side, w.now)
			end
		end
	end

	-- T-096 part 3 setter-call rule (Bot.SetByTempo): at our set touch's plan, a hitter whose called attack still meets
	-- the real set keeps it (no new task: its run-up / charge timing stands) and the others cover it. Also when the
	-- real set would cross the net untouched (the plan reads it as the other side's ball). A call the set missed is
	-- replanned by the touch-3 plan below. true = kept (the tasks are final).
	local function keepCall(): boolean
		local prev = w.prev
		if
			prev == nil
			or Tune.get("Bot.SetByTempo") < 0.5
			or w.kind ~= "Set"
			or rally.possession ~= team
			or rally.touches ~= 2
		then
			return false
		end
		for _, b in mine do
			local old = prev[b.id]
			if old and old.callTakeoff and BotBrain.callHolds(old, traj, w.now) then
				setPhase("transition")
				tasks[b.id] = nil
				-- the Stillpoint choice the touch-3 plan makes for a fresh attack, on the kept one (its jump may be
				-- behind it already: then the charge counts from now, a lower bound)
				if not old.stillpoint and stillpointReady(b.id) then
					local tc = old.contactAt :: number
					local speedPower = TouchMath.spikeSpeed(TouchMath.spikeCharge(tc - (old.jumpAt or w.now)))
						/ Tune.get("Spike.MaxSpeed")
					-- R-176: the best open cell's margin is below StillpointMargin = no cell reaches it
					old.stillpoint = not BotBrain.anyOpenCell(
						Trajectory.positionAt(traj, tc),
						speedPower,
						side,
						BotBrain.defenders(w.bots, if team == "A" then "B" else "A", reactionOf(w)),
						Config.Bot.StillpointMargin
					)
				end
				cover(old.callTakeoff :: Vector3, b.id)
				return true
			end
		end
		return false
	end

	if landSide ~= side then
		if keepCall() then
			return tasks
		end
		-- Defending: block the opponents' set near the net (not in 1v1).
		if w.kind == "Set" and n >= 2 and rally.possession ~= team then
			local block, pa = assignBlock(w, team, mine, untilT, tasks)
			if six and pa then
				readSpots(w, team, mine, tasks, block, pa)
			end
			if six and BotBrain.quickCommitOn() then
				BotBrain.quickCommit(w, team, mine, untilT, tasks, pa) -- A-151
			end
		end
		return tasks
	end

	-- The ball comes to us.
	if rally.serveLive and rally.servingTeam == team then
		return tasks -- our own serve came back off the net: never touch it (ServeTouch)
	end
	untilT = BotBrain.readEnd(plan) -- R-104: a tape ball is read past the tape
	local touchNo = if rally.possession == team then rally.touches + 1 else 1
	if touchNo > Config.Rules.MaxTouches then
		return tasks
	end
	setPhase("transition")
	-- R-069 fix 4: the dig plan's transition spots; holdCover gives a committed member its run back (touch 1 only: the
	-- touch-2 plan after the dig moves everyone to transition)
	local phaseTasks = if six and touchNo == 1 then table.clone(tasks) else nil
	local function done(): { [number]: Task }
		if phaseTasks then
			BotBrain.holdCover(w.prev, tasks, phaseTasks)
		end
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
		return done()
	end
	local yR = BotBrain.STANDING_Y + 0.2
	local tR, pR = descendingAt(traj, yR, w.now, untilT, side)

	-- Attacker for a set (fewer than 6): the non-setter nearest the net (the setter itself in 1v1).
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
		-- T-096 part 3 setter-call rule: a called attack that still meets the real set is kept (keepCall)
		if keepCall() then
			return tasks
		end
		local bestAttack: AttackPlan? = nil
		local bestBot: BotView? = nil
		local random = Tune.get("Bot.AttackGridRandom") >= 0.5
		local offset = gridOffset() -- A-088 item 2: one draw per plan
		local planned = BotBrain.setForOf(w.prev, mine) -- R-192: the set plan's hitter (nil = flag 0 / none)
		local options: { AttackOption } = {}
		for _, b in candidates do
			local a = BotBrain.planAttackChoice(b, traj, w.now, untilT, facing, offset)
			if a then
				table.insert(options, { bot = b, plan = a })
			end
		end
		local pick = BotBrain.pickAttacker(options, planned)
		if pick then
			bestAttack, bestBot = pick.plan, pick.bot
		end
		if bestAttack and bestBot then
			local a = bestAttack :: AttackPlan
			local sp = false
			if stillpointReady(bestBot.id) then
				-- Stillpoint when the best open cell's predicted margin is small (no open cell at all counts too).
				local contact = Trajectory.positionAt(traj, a.tc)
				local speedPower = TouchMath.spikeSpeed(TouchMath.spikeCharge(a.tc - a.jumpAt))
					/ Tune.get("Spike.MaxSpeed")
				-- R-176: the best open cell's margin is below StillpointMargin = no cell reaches it
				sp = not BotBrain.anyOpenCell(
					contact,
					speedPower,
					side,
					BotBrain.defenders(w.bots, if team == "A" then "B" else "A", reactionOf(w)),
					Config.Bot.StillpointMargin
				)
			end
			tasks[bestBot.id] = attackTask(w, bestBot, a, facing, sp, if random then offset else nil)
			cover(a.takeoff, bestBot.id)
			return tasks
		end
		-- Free ball: a receive deep into the opponent's court.
		if Tune.get("Bot.ReceiveIntercept") >= 0.5 then
			-- R-063 fix 1: the pass target is drawn first (the box faces it), then the nearest bot that makes the ball
			local probe = pR or Trajectory.positionAt(traj, untilT)
			local deep = Vector3.new(-side * 40, 0, BotBrain.range(w.rng, -20, 20))
			for _, b in nearestFirst(candidates, probe) do
				local ic = interceptFor(w, b, traj, untilT, side, deep, tR, pR)
				if ic then
					tasks[b.id] = receiveTask(w, b, ic.t, ic.ball, deep, "free", ic.root, ic.sweet)
					return tasks
				end
			end
		elseif tR and pR then
			for _, b in nearestFirst(candidates, pR) do
				if reachW(w, b, pR, tR - 0.1) then
					local deep = Vector3.new(-side * 40, 0, BotBrain.range(w.rng, -20, 20))
					tasks[b.id] = receiveTask(w, b, tR, pR, deep, "free")
					return tasks
				end
			end
		end
	end

	if touchNo == 2 then
		local tS, pS = descendingAt(traj, BotBrain.STANDING_Y + Tune.get("Set.BoxUp"), w.now, untilT, side)
		if tS and pS then
			local who: BotView? = nil
			for _, b in candidates do
				if b.role == "setter" and reachW(w, b, pS, tS - 0.1) then
					who = b
				end
			end
			local outOfSystem = false
			if not who then
				local bids: { BotTeam.Bid } = {}
				for _, b in candidates do
					if b.role ~= "setter" then
						local cost = arrival(w, b, pS)
						table.insert(
							bids,
							{ id = b.id, role = b.role, cost = cost, deadline = tS - 0.1 - w.now }
						)
					end
				end
				local owner = BotTeam.call(bids, 2, BotBrain.prevOwnerOf(w.prev, bids, 2)) -- R-069 fix 5
				for _, b in candidates do
					if owner and b.id == owner.id then
						who = b
					end
				end
				outOfSystem = true
			end
			if who then
				local setter = who :: BotView
				-- the set from contact (t, p) (a jump set's take-off `jump`): the call, else the team's choice, and its
				-- value for BotBrain.jumpSetPick (a reachable call ranks above every choice: 100 + its tempo's rank)
				local function plannedSet(
					t: number,
					p: Vector3,
					jump: SetJump?
				): (Vector3?, number?, TempoPlan?, SetCall.Info?, number?)
					local spot, hitter, tempoPlan
					local value: number? = nil
					local callInfo: SetCall.Info? = nil
					if w.call and not setter.human then
						spot, hitter, tempoPlan, callInfo = BotBrain.callSet(w, mine, setter, t, p, jump)
						if spot and callInfo then
							local order = SetCall.order(callInfo.called)
							value = 100 + #order - (table.find(order, callInfo.tempo) or #order)
						end
					end
					if spot == nil and six then
						spot, hitter, tempoPlan, value =
							chooseSet(w, team, mine, setter, t, p, outOfSystem, jump)
					end
					return spot, hitter, tempoPlan, callInfo, value
				end
				local spot, hitter, tempoPlan, callInfo, setValue = plannedSet(tS, pS, nil)
				-- T-137: a jump set when it scores better (Bot.JumpSet; never out of system or for a human)
				local jumpSet: JumpSetCandidate? = nil
				local tally = w.jumpSetTally
				local why: { [string]: number }? = if tally then {} else nil -- R-165 (recording only)
				local looked, found = false, 0
				if Tune.get("Bot.JumpSet") >= 0.5 and not setter.human and not outOfSystem then
					local jumps = BotBrain.jumpSetCandidates(w, setter, traj, untilT, side, why)
					looked, found = true, #jumps
					if #jumps > 0 then
						local target = BotTeam.setterTarget(side)
						local stand: SetPick = {
							t = tS,
							y = pS.Y,
							drift = flatDist(pS, target),
							value = setValue,
							passOff = flatDist(pS, target),
						}
						local audit = w.setAudit
						w.setAudit = nil -- the audit records the set taken (re-planned below for a jump)
						local picks: { SetPick } = {}
						for _, c in jumps do
							local _, _, _, _, v = plannedSet(c.t, c.p, { at = c.jumpAt, vy0 = c.vy0 })
							table.insert(picks, {
								t = c.t,
								y = c.p.Y,
								drift = flatDist(c.p, target),
								value = v,
								passOff = stand.passOff,
								jump = c,
							})
						end
						w.setAudit = audit
						local best = BotBrain.jumpSetPick(stand, picks, why)
						if best.jump then
							local c = best.jump :: JumpSetCandidate
							jumpSet = c
							spot, hitter, tempoPlan, callInfo, setValue =
								plannedSet(c.t, c.p, { at = c.jumpAt, vy0 = c.vy0 })
							if audit then
								audit.jump = c.charge
							end
						end
					end
				end
				if tally and not setter.human then
					JumpSetTally.plan(tally, team, traj, looked, found, jumpSet ~= nil, why)
				end
				if not spot then
					local fallSpot, fallHitter = attackSpot(if n > 1 then setter.id else nil)
					spot, hitter = fallSpot, fallHitter
					-- T-096 part 3 step 3 (A-109): with Bot.SetByTempo on, a 6v6 bot set with no hitter option at all is
					-- the capped "Max" set toward that spot, never the uncapped legacy set
					if
						six
						and not setter.human
						and tempoPlan == nil
						and Tune.get("Bot.SetByTempo") >= 0.5
					then
						local sp = fallSpot
						local tSet = if jumpSet then jumpSet.t else tS
						local pSet = if jumpSet then jumpSet.p else pS
						local jmp: SetJump? = if jumpSet
							then { at = jumpSet.jumpAt, vy0 = jumpSet.vy0 }
							else nil
						local tc, contact =
							BotBrain.setContact(w.traj, w.now, tSet, pSet, flat(sp) - flat(pSet), jmp)
						local power = BotBrain.setPower(setter, tc)
						local maxPlan = BotBrain.maxSet(contact, sp, power)
						if maxPlan then
							maxPlan.at, maxPlan.power = tc, power
							tempoPlan = maxPlan
						end
					end
					-- T-223: the fall-back set to a human (the player nearest the net) is his tight set (not over before his
					-- point, T-238) too: the
					-- slowest tempo first (nobody was ready), else the legacy set as before
					local fallView: BotView? = nil
					for _, b in mine do
						if b.id == fallHitter then
							fallView = b
						end
					end
					if
						fallView
						and BotBrain.humanHitter(fallView)
						and not setter.human
						and tempoPlan == nil
					then
						local tSet = if jumpSet then jumpSet.t else tS
						local pSet = if jumpSet then jumpSet.p else pS
						local jmp: SetJump? = if jumpSet
							then { at = jumpSet.jumpAt, vy0 = jumpSet.vy0 }
							else nil
						local face = Vector3.new(side * BotBrain.humanNetDistance(), fallSpot.Y, fallSpot.Z)
						local tc, contact =
							BotBrain.setContact(w.traj, w.now, tSet, pSet, flat(face) - flat(pSet), jmp)
						local power = BotBrain.setPower(setter, tc)
						for _, tempo in BotBrain.HUMAN_FALLBACK_TEMPOS do
							local hp = BotBrain.humanSet(
								w.traj,
								tc,
								contact,
								fallSpot.Z,
								tempo,
								power,
								side,
								math.abs(fallSpot.X)
							)
							if hp then
								tempoPlan = hp
								spot = Vector3.new(hp.target.X, fallSpot.Y, hp.target.Z)
								break
							end
						end
					end
				end
				-- T-147 (Bot.Ape): attack the pass now when it beats this set (6v6 bot play only: never on a player's
				-- call or a human setter's ball)
				if Tune.get("Bot.Ape") >= 0.5 and six and not setter.human and w.call == nil then
					local offset = gridOffset()
					local ape = BotBrain.apeChoice(w, team, candidates, untilT, offset)
					local audit = w.setAudit
					if audit then
						-- A-150 step 1: the ape's planned value next to the best set's (recording only; nil at flag 0)
						audit.apeLooked = true
						audit.setValue = setValue
						if ape then
							audit.apeBot = ape.bot.id
							audit.apeValue = ape.value
							audit.apeQuality = BotBrain.attackQuality(ape.plan)
							audit.apeBlockers = ape.blockers
							audit.apeTc = ape.plan.tc
							audit.apeContact = { ape.contact.X, ape.contact.Y, ape.contact.Z }
						end
					end
					if ape and BotBrain.apeWins(ape.value, setValue) then
						local a = ape.plan
						local sp = false
						if stillpointReady(ape.bot.id) then
							sp = not BotBrain.anyOpenCell(
								ape.contact,
								BotBrain.attackQuality(a),
								side,
								BotBrain.defenders(w.bots, if team == "A" then "B" else "A", reactionOf(w)),
								Config.Bot.StillpointMargin
							)
						end
						local random = Tune.get("Bot.AttackGridRandom") >= 0.5
						tasks[ape.bot.id] = attackTask(
							w,
							ape.bot,
							a,
							BotBrain.netFacing(side),
							sp,
							if random then offset else nil
						)
						tasks[ape.bot.id].ape = true
						cover(a.takeoff, ape.bot.id)
						if audit then
							audit.ape = ape.bot.id -- the ape was taken
						end
						return tasks
					end
				end
				local point = spot :: Vector3
				local own = if jumpSet
					then setTask(w, setter, jumpSet.t, jumpSet.p, point, tempoPlan)
					else setTask(w, setter, tS, pS, point, tempoPlan)
				if jumpSet then
					BotBrain.jumpSetTask(own, jumpSet)
				end
				own.call = callInfo
				if BotBrain.plannedHitterOn() and hitter ~= setter.id then
					own.setFor = hitter -- R-192: the touch-3 plan on this set gives the attack to this hitter
				end
				tasks[setter.id] = own
				local tSet = if jumpSet then jumpSet.t else tS -- T-137: the set's own contact
				local slack = tS - 0.1 - w.now - arrival(w, setter, pS)
				local off = if outOfSystem then math.huge else flatDist(pS, BotTeam.setterTarget(side))
				if six and BotBrain.backupWorth(slack, off, setter.human == true) then
					local bbids: { BotTeam.Bid } = {}
					for _, b in candidates do
						local cost = arrival(w, b, pS)
						table.insert(
							bbids,
							{ id = b.id, role = b.role, cost = cost, deadline = tS - 0.1 - w.now }
						)
					end
					-- R-074 item 2: never the hitter, nor anyone with an approach this play.
					backup(w, candidates, bbids, {}, setter.id, tSet, own, point, tasks, true, function(x)
						return x.id == hitter or BotTeam.attackOption(x.role, positionOf(x)) ~= nil
					end)
				end
				if hitter and hitter ~= setter.id then
					local hb: BotView? = nil
					for _, x in mine do
						if x.id == hitter then
							hb = x
						end
					end
					-- T-096 part 3 setter-call rule: with a called tempo the hitter attacks the planned set now (its run-up
					-- and charge start before the touch) and the others cover that play; the base task below only when no
					-- attack meets the planned set.
					local calledTask: Task? = nil
					if hb and not hb.busy and not hb.airborne and tempoPlan and tempoPlan.at then
						local setTraj = BotBrain.calledSet(traj, tempoPlan)
						if setTraj then
							local facing = BotBrain.netFacing(side)
							local random = Tune.get("Bot.AttackGridRandom") >= 0.5
							local offset = gridOffset()
							local lead = BotBrain.aimCommitLead(difficulty(w))
							local a = BotBrain.calledPlan(hb, setTraj, tempoPlan, w.now, facing, offset, lead)
							if a then
								local at = attackTask(w, hb, a, facing, false, if random then offset else nil)
								at.callBall = Trajectory.positionAt(setTraj, a.tc)
								at.callTakeoff = a.takeoff
								tasks[hitter] = at
								calledTask = at
								cover(a.takeoff, hitter)
							end
						end
					end
					if hb and not hb.busy and not hb.airborne and calledTask == nil then
						local approach = point + Vector3.new(side * 4, 0, 0)
						tasks[hitter] = {
							kind = "base",
							goal = approach,
							-- T-096 part 3: at the approach spot Bot.HitterReady before a tempo set arrives (a quick
							-- leaves no 0.3 s after the set)
							goalAt = if tempoPlan
								then math.min(tSet + 0.3, tSet + tempoPlan.flight - Config.Bot.HitterReady)
								else tSet + 0.3,
							facing = BotBrain.netFacing(side),
						}
					end
				end
				return tasks
			end
		end
	end

	-- Touch 1 (or a 2nd touch with no set): receive toward the setter (the attack spot on touch 2), or dive.
	local target = if touchNo == 1 or n == 1
		then (if six then BotTeam.setterTarget(side) else BotBrain.setterSpot(side))
		else (attackSpot(nil))
	local bids: { BotTeam.Bid } = {}
	local dives: { [number]: Task } = {}
	local receives: { [number]: Intercept } = {}
	local diveMode = BotBrain.diveSearchMode() -- R-063 fix 3
	for _, b in candidates do
		local ok = false
		local ic = interceptFor(w, b, traj, untilT, side, target, tR, pR)
		if ic and diveMode == 2 then
			-- R-063 fix 3 mode 2: the bot's cheapest dive bids against its own receive; the cheaper one is its bid
			local d, o = BotBrain.diveSearch(w, b, traj, untilT)
			local cost = if o then BotBrain.diveBidCost(o, w.now) else math.huge
			if d and cost < ic.cost then
				dives[b.id] = d
				table.insert(bids, { id = b.id, role = b.role, cost = cost, deadline = cost })
				ok = true
			end
		end
		if ic and not ok then
			receives[b.id] = ic
			table.insert(bids, { id = b.id, role = b.role, cost = ic.cost, deadline = ic.t - 0.1 - w.now })
			ok = true
		end
		if not ok and diveMode >= 1 then
			local d, o = BotBrain.diveSearch(w, b, traj, untilT)
			if d and o then
				local cost = BotBrain.diveBidCost(o, w.now)
				dives[b.id] = d
				table.insert(bids, { id = b.id, role = b.role, cost = cost, deadline = cost })
			end
		elseif not ok then
			local d = diveTask(w, b, traj, untilT)
			if not d and BotBrain.coverWindow(w.kind) then
				d = BotBrain.windowDive(w, b, traj, untilT) -- R-108 / R-110: the short low window of a rebound / spike
			end
			if d then
				local cost = d.goalAt - w.now + Config.Bot.DivePenalty
				dives[b.id] = d
				table.insert(bids, { id = b.id, role = b.role, cost = cost, deadline = cost })
			end
		end
	end
	local owner = BotTeam.call(bids, touchNo, BotBrain.prevOwnerOf(w.prev, bids, touchNo)) -- R-069 fix 5
	if not owner and not BotBrain._noStickyForTests then
		BotBrain.stickyIntercept(w, candidates, tR, pR, target, tasks)
	end
	if owner then
		local me: BotView = candidates[1]
		for _, x in candidates do
			if x.id == owner.id then
				me = x
			end
		end
		local dive = dives[me.id]
		local ic = receives[me.id]
		if dive then
			tasks[me.id] = dive
		elseif ic then
			local own = receiveTask(w, me, ic.t, ic.ball, target, "receive", ic.root, ic.sweet)
			tasks[me.id] = own
			local slack = owner.deadline - owner.cost
			if six and BotBrain.backupWorth(slack, nil, me.human == true) then
				-- R-074 item 2: a safe human owner's backup is never the setter or an attacker.
				local humanOnly = slack >= Tune.get("Bot.BackupSlack")
				backup(w, candidates, bids, dives, me.id, ic.t, own, target, tasks, false, function(x)
					return humanOnly
						and (x.role == "setter" or BotTeam.attackOption(x.role, positionOf(x)) ~= nil)
				end)
			end
		end
		if touchNo == 1 and n > 1 and not six then
			for _, x in mine do
				if x.role == "setter" and x.id ~= me.id and not x.busy and not x.airborne then
					tasks[x.id] = {
						kind = "base",
						goal = BotBrain.setterSpot(side),
						goalAt = (tR or w.now) + 0.5,
						facing = BotBrain.netFacing(side),
					}
				end
			end
		end
	end
	return done()
end

-- R-176: one plan's tasks. Every attack scan inside it shares the ball positions it samples on w.traj (scanBall), so
-- the five hitter candidates' scans compute each grid point once.
function BotBrain.assign(w: World, team: string, stillpointReady: (number) -> boolean): { [number]: Task }
	scanMemo = { traj = w.traj, pos = {} }
	local tasks = assignTasks(w, team, stillpointReady)
	scanMemo = nil
	return tasks
end

-- T-090 spec 2: commit at the hitter's take-off --------------------------------------------------------------------

-- Seconds a defender waits after seeing the take-off before it commits: none at difficulty 1.
function BotBrain.commitDelay(d: number): number
	return (1 - math.clamp(d, 0, 1)) * Config.Bot.ExtraReaction
end

-- The predicted contact of an airborne hitter on the live set: the first time the set's path is closest (flat) to the
-- hitter's hand column (root + facing x Spike.HandForward + right x Spike.HandSide), within Spike.HitboxRadius (+ the
-- touch growth) + 1. A-153(b) (Bot.TakeoffJumpRead 1): with the hitter's visible vertical speed (hitter.vy), never before its hand can be at
-- the ball. The hand rides the observed jump (root Y + rise(vy, t - now) + Spike.HandUp). Inside the column, the reach
-- time is the first time on the way up that the ball is at most APEX_REACH above the hand (planAttack's rule:
-- contactTau), else the jump's apex if the ball is within the hit sphere there. The contact is the later of the flat
-- pass and the reach time. So a long-hang running hitter whose set crosses its column while it is still rising is read
-- where its hand comes up to the ball, not at the flat pass. No reach time (or hitter.vy nil, or the flag 0) = the flat pass.
-- R-187: a reach needs the ball inside the band −sphere ≤ gap ≤ APEX_REACH (the apex step: |gap| ≤ sphere). A ball more
-- than the hit sphere under the hand (the hitter jumped over the path) is not a reach; the scan goes on to the apex.
-- Returns (time, point, reached) or nil. `reached` is true only when the seen jump meets the ball (a reach time was
-- found with vy given); attackTakeoff ranks those first.
BotBrain._flatContactForTests = false -- A-153(b) mutation: ignore the seen jump (the flat pass only)
-- A-161 (test only, never in Config): seconds added to the seen-jump read's time (Bot.TakeoffJumpRead 1 with a seen vy;
-- the contact is the ball there, never before now). tools/read_cause / match_record readshift=<s>: flag 1 + -0.1 puts
-- back the flat read's early bias to tell downstream timing apart from the hitter pick and the place. 0 = off.
BotBrain._readShiftForTests = 0
-- Q-117 (test only): true = the shift moves only the read's times (contact time, the spike's start, the speed read from
-- tc - take-off); the place (contact point, block window anchors) stays at the unshifted read. false = time and place.
BotBrain._readShiftTimeOnlyForTests = false

function BotBrain.predictContact(
	traj: Trajectory.Trajectory,
	hitter: BotView,
	now: number,
	untilT: number
): (number?, Vector3?, boolean, number?)
	local facing = TouchMath.flatUnit(hitter.facing) or Vector3.xAxis
	local hand = flat(hitter.pos)
		+ facing * Tune.get("Spike.HandForward")
		+ facing:Cross(Vector3.yAxis) * Tune.get("Spike.HandSide")
	-- T-141 / A-140: the hand column grows with the spike sphere's reach (TouchMath.touchGrowth)
	local limit = Tune.get("Spike.HitboxRadius") + TouchMath.touchGrowth() + 1
	local vy = if BotBrain._flatContactForTests or Tune.get("Bot.TakeoffJumpRead") < 0.5
		then nil
		else hitter.vy
	local shift = if vy ~= nil then BotBrain._readShiftForTests else 0
	local handY = hitter.pos.Y + Tune.get("Spike.HandUp")
	local sphere = Tune.get("Spike.HitboxRadius") + TouchMath.touchGrowth()
	-- the jump's apex, to the nearest step of the scan
	local run = hitter.run == true -- T-241: the jump's own float
	local apexAt = if vy ~= nil then now + BotBrain.apexTime(math.max(vy, 0), run) - 1 / 120 else math.huge
	local bestT: number?, bestD = nil, math.huge
	local reachT: number? = nil
	local t = now
	while t <= untilT do
		local p = Trajectory.positionAt(traj, t)
		local d = flatDist(p, hand)
		if d < bestD then
			bestT, bestD = t, d
		end
		if vy ~= nil and reachT == nil and d <= limit then
			local gap = p.Y - (handY + BotBrain.rise(vy, t - now, run))
			if gap <= BotBrain.APEX_REACH and gap >= -sphere then
				reachT = t
			elseif t >= apexAt then
				-- the apex: met there if the ball is within the hit sphere (above or under the hand), else no reach time
				reachT = if math.abs(gap) <= sphere then t else nil
				vy = nil
			end
		end
		t += 1 / 60
	end
	if not bestT or bestD > limit then
		return nil, nil, false
	end
	local tc = if reachT and reachT > bestT then reachT else bestT
	local placeAt = tc
	if shift ~= 0 then
		tc = math.max(now, tc + shift)
		if not BotBrain._readShiftTimeOnlyForTests then
			placeAt = tc
		end
	end
	return tc, Trajectory.positionAt(traj, placeAt), reachT ~= nil, placeAt
end

-- The opponent of `team` taking off to attack the live set (visible: it is in the air under the set's path), or nil.
-- T-148 (Bot.ThreatRead): also under the opponent's pass or dig with a touch left (an ape), for a hitter facing the net.
-- R-187 (Bot.TakeoffJumpRead 1): a body whose seen jump meets the ball (predictContact's `reached`) ranks before every
-- flat-only one, then the earliest contact; a jumper that can't reach (decoy, mistimed, under the path) is the read
-- only when nobody reaches. At flag 0 nobody is `reached`, so the pick is the earliest flat pass, as before.
BotBrain._rankReachedForTests = true -- R-187 mutation: false = earliest contact only (a decoy's flat pass wins)
function BotBrain.attackTakeoff(w: World, team: string): BotView?
	if w.rally.possession == team or w.rally.possession == nil or not BotBrain.threatKind(w.kind) then
		return nil
	end
	local ape = w.kind ~= "Set"
	if ape and w.rally.touches >= Config.Rules.MaxTouches then
		return nil
	end
	local untilT = BotBrain.planEnd(w.plan)
	local best: BotView?, bestT, bestR = nil, math.huge, false
	for _, o in w.bots do
		if o.team ~= team and o.airborne and o.id ~= w.toucher and (not ape or facesNet(o)) then
			local t, _, reached = BotBrain.predictContact(w.traj, o, w.now, untilT)
			local r = reached and BotBrain._rankReachedForTests
			if t and ((r and not bestR) or (r == bestR and t < bestT)) then
				best, bestT, bestR = o, t, r
			end
		end
	end
	return best
end

-- T-148 step 2: the read of an attacker already in the air (`hitter`, first seen in the air at `takeoffAt`) as a
-- PredictedAttack: the contact where the live ball meets its hand column (predictContact), the speed its jump timing
-- gives, the window +- Bot.ReadSpreadFloor (blockReread's airborne read, with the plan's spike and kind "air"). nil =
-- its hand column misses the ball.
function BotBrain.takeoffRead(w: World, team: string, hitter: BotView, takeoffAt: number): PredictedAttack?
	local side = BotBrain.sideSign(team)
	local untilT = BotBrain.planEnd(w.plan)
	local tc, contact, _, placeAt = BotBrain.predictContact(w.traj, hitter, w.now, untilT)
	if not tc or not contact then
		return nil
	end
	local sp = TouchMath.spikeSpeed(TouchMath.spikeCharge(tc - takeoffAt)) / Tune.get("Spike.MaxSpeed")
	local spread = Config.Bot.ReadSpreadFloor
	local hw = Court.halfWidth() - 2
	local target = Vector3.new(side * 30, 0, math.clamp(contact.Z, -hw, hw))
	return {
		hitter = hitter,
		tc = tc,
		kind = "air",
		spread = spread,
		contact = contact,
		speedPower = sp,
		spike = (TouchMath.buildSpikeTo(contact, target, sp, -side, tc)),
		window = BotBrain.readWindow(
			w.traj,
			tc,
			placeAt,
			sp,
			-side,
			w.now,
			untilT,
			spread,
			BotBrain.directionCells(w, team, hitter, contact, sp, tc)
		),
	}
end

-- T-148 step 2: a grounded blocker's block `task` re-timed on the take-off read's plan `bp` at `now`: the highest
-- charge up to bp.charge whose jump peaks at the read crossing and can still be charged (from `chargeFrom` when the
-- blocker is already charging: the held charge carries, BotDriver.chargeStale; else the charge starts no earlier than
-- now); none = jump now with what is held (a late box, still rising at the crossing). Returns (jumpAt, charge), or nil
-- when the task's own peak is within Bot.ThreatRetimeMin of the crossing (or it has no jump). A-171 (a)
-- (Bot.BlockWipeAware): a third value `true` = no timing tops the read (BotBrain.blockClean); the caller drops the block.
function BotBrain.retimeBlock(
	task: Task,
	bp: BlockPlan,
	now: number,
	chargeFrom: number?
): (number?, number?, boolean)
	local oldJ = task.jumpAt
	if oldJ == nil then
		return nil, nil, false
	end
	local ct = Tune.get("Jump.ChargeTime")
	local function apex(c: number): number
		return BotBrain.apexTime(BotBrain.launchVy(c, false))
	end
	-- A-164 step 3 (Bot.BlockWipeAware): a timing that leaves the read crossing in the box's wipe band takes the clean
	-- one (BotBrain.wipeAwareJump, charged from chargeFrom or now) when one fits; A-171 (a): else no block
	local wipeAware = BotBrain.blockWipeAwareOn()
	local function clean(j: number, c: number): (number?, number?, boolean)
		if wipeAware and not BotBrain.blockClean(bp, j, c) then
			local wj, wc = BotBrain.wipeAwareJump(bp, chargeFrom or now, now)
			if wj then
				return wj, wc, false
			end
			return nil, nil, true
		end
		return j, c, false
	end
	if math.abs(oldJ + apex(task.jumpCharge or 0) - bp.crossAt) <= Tune.get("Bot.ThreatRetimeMin") then
		if wipeAware and not BotBrain.blockClean(bp, oldJ, task.jumpCharge or 0) then
			local wj, wc = BotBrain.wipeAwareJump(bp, chargeFrom or now, now)
			if wj then
				return wj, wc, false
			end
			return nil, nil, true
		end
		return nil, nil, false
	end
	local n = 20
	for i = 0, n do
		local c = bp.charge * (1 - i / n)
		local j = bp.crossAt - apex(c)
		local ok = if chargeFrom then j >= now and j - chargeFrom >= c * ct - 1e-9 else j - c * ct >= now
		if ok then
			return clean(j, c)
		end
	end
	local held = if chargeFrom then math.clamp((now - chargeFrom) / ct, 0, bp.charge) else 0
	return clean(now, held)
end

-- A-147: how far along the net (studs) a block glide pressed at the take-off carries the root in `dt` s of flight
-- (BotDriver.steerAir's input: the side held from the take-off, acting Bot.AirInputDelay later, toward
-- Movement.WalkSpeed at Bot.AirAccel; a standing block leaves the floor with no carry). 0 when dt <= 0 or with
-- Bot.BlockGlide off.
function BotBrain.glideReach(dt: number): number
	if dt <= 0 or Tune.get("Bot.BlockGlide") < 0.5 then
		return 0
	end
	local seg = {
		{
			from = 0,
			at = Tune.get("Bot.AirInputDelay"),
			side = 1,
			target = Vector3.new(0, 0, Tune.get("Movement.WalkSpeed")),
		},
	}
	local off = JumpMath.steer(Vector3.zero, dt, seg :: any, Tune.get("Bot.AirAccel"))
	return math.abs(off.Z)
end

-- A-147: whether a grounded blocker `b` on a block from root `goal` (due at `goalAt`) jumping at `jumpAt` can put its
-- box on the read crossing `bp.cross` by bp.crossAt: (lateral gap from its take-off root to the crossing) - (the
-- glide's reach, glideReach) against the box's half span (BotBrain.blockHalfSpan). The take-off root is `goal` when
-- the body reaches it by goalAt (reachW), else where it stands. Returns the slack (studs; >= 0 = it covers; < 0 =
-- that far short).
function BotBrain.crossSlack(
	w: World,
	b: BotView,
	goal: Vector3,
	goalAt: number,
	jumpAt: number,
	bp: BlockPlan
): number
	local root = if reachW(w, b, goal, goalAt) then goal else b.pos
	local c = BotBrain.blockCentre(root, b.side)
	local gap = math.abs(c.Z - bp.cross.Z)
	return BotBrain.blockHalfSpan() - (gap - BotBrain.glideReach(bp.crossAt - jumpAt))
end

-- T-148 step 2: the block on a take-off read `pa` (BotBrain.takeoffRead) for a team with no block task: assignBlock
-- on that read (part 7's planned jump when it can still be charged, else the search's late jump; never the tap
-- block). Returns the block tasks by bot id (empty in 1v1 or with no block).
function BotBrain.takeoffBlock(w: World, team: string, pa: PredictedAttack): { [number]: Task }
	local mine: { BotView } = {}
	for _, b in w.bots do
		if b.team == team then
			table.insert(mine, b)
		end
	end
	local tasks: { [number]: Task } = {}
	if #mine >= 2 and #pa.window > 0 then
		assignBlock(w, team, mine, BotBrain.planEnd(w.plan), tasks, pa)
	end
	return tasks
end

-- A-151 (Q-106): the commit block on the quick (Bot.QuickCommit). 1 = at the set contact, when the visible set's path
-- heads to a contact a front-row opponent's approach can reach early (BotBrain.quickThreat: at least
-- Bot.QuickCommitLead before the set read's contact, or with no read), the front-row blocker that can put the highest
-- box on that contact's crossing starts its jump charge at the set (BotBrain.quickCommit); the take-off read
-- (BotDriver.takeoffBlock) then re-times its take-off on the hitter's visible take-off, with the charge held from the set.
function BotBrain.quickCommitOn(): boolean
	return Tune.get("Bot.QuickCommit") >= 0.5
end

export type QuickThreat = {
	hitter: BotView,
	tc: number,
	contact: Vector3,
	speedPower: number,
	bp: BlockPlan,
	late: BlockPlan, -- the same hitter's latest reachable contact's block plan (capped at the read's contact)
}

-- A-151: the earliest contact on the visible set `w.traj` a front-row opponent of `team` (not the setter, not in the
-- air) can make: its root under the ball (BotBrain.NET_CLEAR .. Bot.QuickNetDist off the net, in court) reachable at
-- Movement.SprintSpeed (+ the spike sphere's reach) by a take-off no earlier than now, and the ball at most
-- Bot.ReadBand above the hand of a running or standing jump at charge 0 or 1 (a human may charge before the set) by
-- then; the ball above the tape. Visible state only (positions, the set's path, rotation); never the hitter's plan.
-- nil when none is at least Bot.QuickCommitLead before `readTc` (nil readTc = no read: any early contact counts),
-- or its spike crosses nowhere.
function BotBrain.quickThreat(w: World, team: string, untilT: number, readTc: number?): QuickThreat?
	local side = BotBrain.sideSign(team)
	local oppSide = -side
	local facing = BotBrain.netFacing(oppSide)
	local cands: { BotView } = {}
	local charging = Tune.get("Bot.QuickCharging") >= 0.5
	for _, o in w.bots do
		if
			o.team ~= team
			and o.id ~= w.toucher
			and not o.airborne
			and BotTeam.isFront(positionOf(o))
			and (o.busy or not charging)
		then
			table.insert(cands, o)
		end
	end
	if #cands == 0 then
		return nil
	end
	local lastT = (readTc or math.huge) - Tune.get("Bot.QuickCommitLead")
	local jumps: { { vy: number, ta: number, run: boolean } } = {}
	for _, c in { 0, 1 } do
		for _, running in { false, true } do
			local vy = BotBrain.launchVy(c, running)
			table.insert(jumps, { vy = vy, ta = BotBrain.apexTime(vy, running), run = running })
		end
	end
	local handBase = BotBrain.STANDING_Y + Tune.get("Spike.HandUp") + Config.Bot.ReadBand
	local floorY = Config.Court.NetHeight + Config.Ball.Diameter / 2
	local netDist = Tune.get("Bot.QuickNetDist")
	local hw = Court.halfWidth()
	local slack = Tune.get("Spike.HitboxRadius") + TouchMath.touchGrowth()
	local sprint = Tune.get("Movement.SprintSpeed")
	local function canHit(
		o: BotView,
		jp: { vy: number, ta: number, run: boolean },
		t: number,
		ball: Vector3,
		root: Vector3
	): boolean
		local ax = root.X * oppSide
		if ball.Y < floorY or ax < BotBrain.NET_CLEAR or ax > netDist or math.abs(root.Z) > hw then
			return false
		end
		local j = math.max(w.now, t - jp.ta)
		return ball.Y <= handBase + BotBrain.rise(jp.vy, t - j, jp.run)
			and flatDist(o.pos, root) <= sprint * (j - w.now) + slack
	end
	local function power(tau: number): number
		return TouchMath.spikeSpeed(TouchMath.spikeCharge(tau)) / Tune.get("Spike.MaxSpeed")
	end
	local function planAt(t: number, sp: number): BlockPlan?
		local window = BotBrain.blockWindow(w.traj, t, sp, oppSide, w.now, untilT, Config.Bot.ReadSpreadFloor)
		return if #window > 0 then BotBrain.blockPlanWindow(window, side) else nil
	end
	local k = 1
	while true do
		local t = w.now + k * BotBrain.READ_STEP
		if t >= untilT - BotBrain.SCAN_TAIL or t > lastT then
			return nil
		end
		local ball = Trajectory.positionAt(w.traj, t)
		local root = flat(ball) - facing * Tune.get("Spike.HandForward")
		do
			for _, o in cands do
				for _, jp in jumps do
					local j = math.max(w.now, t - jp.ta)
					if canHit(o, jp, t, ball, root) then
						local sp = power(t - j)
						local bp = planAt(t, sp)
						if not bp then
							return nil
						end
						-- the fallback take-off: the same hitter's latest contact on the set (to the read's at most)
						local lt, lsp = t, sp
						local endT = math.min(untilT - BotBrain.SCAN_TAIL, readTc or math.huge)
						local kk = k + 1
						while w.now + kk * BotBrain.READ_STEP < endT do
							local t2 = w.now + kk * BotBrain.READ_STEP
							local b2 = Trajectory.positionAt(w.traj, t2)
							local r2 = flat(b2) - facing * Tune.get("Spike.HandForward")
							for _, jp2 in jumps do
								if canHit(o, jp2, t2, b2, r2) then
									lt, lsp = t2, power(t2 - math.max(w.now, t2 - jp2.ta))
									break
								end
							end
							kk += 1
						end
						local late = if lt > t then planAt(lt, lsp) else nil
						return {
							hitter = o,
							tc = t,
							contact = ball,
							speedPower = sp,
							bp = bp,
							late = late or bp,
						}
					end
				end
			end
		end
		k += 1
	end
end

-- A-151: blocker `b`'s best commit on the threat's block plan `bp`: it runs to the plan's block root (if it gets there
-- before the crossing) or stays where it is, starts its charge on arrival (a reaction after now at the earliest) and
-- takes off with the charge (Bot.QuickCommit's 21 steps of 0..1) whose box top at the crossing is highest
-- (blockTopAt; a jump that has landed by then doesn't count). Only a box that can reach the crossing along the net
-- (crossSlack >= 0) counts. Returns (goal root, charge start, jumpAt, charge, box top at the crossing) or nil.
function BotBrain.quickCommitPlan(
	w: World,
	b: BotView,
	bp: BlockPlan
): (Vector3?, number, number, number, number)
	local side = BotBrain.sideSign(b.team)
	local ct = Tune.get("Jump.ChargeTime")
	local spotRoot = BotBrain.blockRoot(bp.spot, side)
	local here = Vector3.new(b.pos.X, BotBrain.STANDING_Y, b.pos.Z)
	local bestGoal: Vector3?, bestFrom, bestJ, bestC, bestTop, bestSlack =
		nil, 0, 0, 0, -math.huge, -math.huge
	for _, opt in
		{
			{ goal = spotRoot, at = w.now + arrival(w, b, spotRoot) },
			{ goal = here, at = w.now + reactionOf(w) },
		}
	do
		if opt.at < bp.crossAt then
			for i = 0, 20 do
				local c = i / 20
				local j = opt.at + c * ct
				local top = BotBrain.blockTopAt(c, bp.crossAt - j)
				if top then
					local s = BotBrain.crossSlack(w, b, opt.goal, opt.at, j, bp)
					if
						s >= 0
						and (top > bestTop + 1e-9 or (math.abs(top - bestTop) <= 1e-9 and s > bestSlack))
					then
						bestGoal, bestFrom, bestJ, bestC, bestTop, bestSlack = opt.goal, opt.at, j, c, top, s
					end
				end
			end
		end
	end
	return bestGoal, bestFrom, bestJ, bestC, bestTop
end

BotBrain._noQuickCommitForTests = false -- A-151 mutation: the threat is found but nobody commits

-- A-151: the commit block on the quick (see BotBrain.quickCommitOn), for a team with its set-time tasks in `tasks`
-- (assignBlock's and readSpots'; `pa` = the set read, nil = none). The front-row blocker (not in the air or busy)
-- whose commit (quickCommitPlan) puts the highest box on the threat's crossing, if that box top reaches the crossing
-- height less a ball radius, takes a block task (defence "quick", the threat's crossing as its glide target)
-- replacing whatever it held: a committed blocker can't help on the pin. Returns the threat (nil = no commit).
function BotBrain.quickCommit(
	w: World,
	team: string,
	mine: { BotView },
	untilT: number,
	tasks: { [number]: Task },
	pa: PredictedAttack?
): QuickThreat?
	local q = BotBrain.quickThreat(w, team, untilT, if pa then pa.tc else nil)
	if not q or BotBrain._noQuickCommitForTests then
		return nil
	end
	local bp = q.bp
	local side = BotBrain.sideSign(team)
	local need = bp.cross.Y - Config.Ball.Diameter / 2
	local best: BotView?, bestGoal: Vector3?, bestFrom, bestJ, bestC, bestTop = nil, nil, 0, 0, 0, -math.huge
	for _, b in mine do
		if not b.airborne and not b.busy and BotTeam.isFront(positionOf(b)) then
			local goal, from, j, c, top = BotBrain.quickCommitPlan(w, b, bp)
			if goal and top >= need and top > bestTop then
				best, bestGoal, bestFrom, bestJ, bestC, bestTop = b, goal, from, j, c, top
			end
		end
	end
	if not best or not bestGoal then
		return nil
	end
	-- the charge starts on arrival and is held; with no take-off read the jump peaks at the late plan's crossing
	local late = q.late
	local ct = Tune.get("Jump.ChargeTime")
	local jumpAt, charge = bestJ, bestC
	for i = 0, 20 do
		local c = 1 - i / 20
		local j = late.crossAt - BotBrain.apexTime(BotBrain.launchVy(c, false))
		if j - bestFrom >= c * ct - 1e-9 then
			jumpAt, charge = j, c
			break
		end
	end
	tasks[best.id] = {
		kind = "block",
		goal = bestGoal,
		goalAt = bestFrom,
		facing = BotBrain.netFacing(side),
		jumpAt = jumpAt + noise(w),
		jumpCharge = charge,
		chargeAt = bestFrom,
		running = false,
		blockCross = bp.cross,
		crossAt = bp.crossAt,
		defence = "quick",
	}
	return q
end

-- A task a new plan must not replace: a pre-dive whose press is due inside the bot's reaction (it can't take it back).
function BotBrain.keepTask(task: Task?, now: number, d: number): boolean
	return task ~= nil
		and task.kind == "predive"
		and task.diveAt ~= nil
		and (task.diveAt :: number) <= now + BotBrain.reaction(d)
end

-- T-099 (A's R-070 note): what a replan did to a commit-time pre-dive still to come (`old`, the bot's task before
-- it): "kept" (BotBrain.keepTask held it, or the new plan is the same dive), "retimed" (R-070's sticky intercept:
-- the same pre-dive's goal with a new dive time), "replaced" (anything else). nil when `old` is not a pending
-- pre-dive. `kept` = keepTask's answer; `new` = the replan's task for the bot (nil = none).
function BotBrain.preDiveFate(old: Task?, new: Task?, kept: boolean): string?
	if old == nil or old.kind ~= "predive" or old.diveAt == nil then
		return nil
	end
	if kept then
		return "kept"
	end
	if new and new.kind == "predive" and new.diveAt ~= nil and flatDist(new.goal, old.goal) < 1e-6 then
		return if math.abs((new.diveAt :: number) - (old.diveAt :: number)) < 1e-9 then "kept" else "retimed"
	end
	return "replaced"
end

-- T-090: the pre-dive on a lane read `o` (its predicted spike path): only when the bot can't run to the read's receive
-- point in time, the read is at least Bot.PreDiveMinP likely, and a dive (diveTask: pressed so the lunge's box meets the
-- ball at ~70 % of Dive.Duration, at the path's low point) reaches it. nil = no pre-dive.
-- T-231 (Q-167 / A-218, Bot.PreDiveFromContact 1): the dive search samples the lane path only from its contact
-- (o.traj.t0, still ahead at the take-off); at 0 it samples from now, i.e. the spike extrapolated backward before the
-- hit, and on an upward-launched (slow / deep) lane the first sample is under the floor: no dive from any bot.
BotBrain._preDiveFromIgnoredForTests = false -- T-231 mutant (tests only): ballFrom never passed
function BotBrain.preDive(w: World, b: BotView, o: BotTeam.LaneOdd): Task?
	local tEnd = o.traj.t0 + o.flight
	local yR = BotBrain.STANDING_Y + 0.2
	local tR = Trajectory.timeAtHeight(o.traj, yR) or tEnd
	local pR = Trajectory.positionAt(o.traj, tR)
	if
		reachW(w, b, Vector3.new(pR.X, BotBrain.STANDING_Y, pR.Z), tR - 0.1)
		or o.p < Tune.get("Bot.PreDiveMinP")
	then
		return nil
	end
	local dive = if BotBrain.diveSearchMode() >= 1
		then (BotBrain.diveSearch(
			w,
			b,
			o.traj,
			tEnd,
			if Tune.get("Bot.PreDiveFromContact") >= 0.5 and not BotBrain._preDiveFromIgnoredForTests
				then o.traj.t0
				else nil
		))
		else diveTask(w, b, o.traj, tEnd) -- R-063 fix 3
	if dive then
		dive.kind = "predive"
		dive.defence = "predive"
	end
	return dive
end

-- T-097 part 2 (slice 1, behind Bot.IntentBoard): the defence from the team's intent board, not fixed spots.
-- `odds` = the lane read, frozen for this call (BotTeam.laneOdds, sorted by p); `members` = the team's bodies that may
-- move (no blockers, nobody airborne / busy), humans included. One TeamIntent auction pass at w.now:
--   * a cell's receive point = where its spike path comes down through standing height + 0.2 (as commitDefence);
--   * a bot's options: one per cell with p >= `minP` ("cell:<i>", kind cover) = stand at that cell's receive point;
--     its area = every read cell whose receive point is within BotTeam.reach() of it (the receive slab's half width);
--   * the reach gate (TeamIntent's canCover): the bot runs to the cell's receive point by its time - 0.1 (reachW), or a
--     dive on the cell's path makes it (diveStart: no rng draw);
--   * a human posts what it covers from where it stands (cells within BotTeam.reach() of its position, visible state):
--     a fact the bots fill around (TeamIntent puts humans first);
--   * the order: each bot's arrival at its nearest option point (TeamIntent freezes it); ties by a seed from contactAt.
--   * A-159 (Bot.BoardCover 1, `cover` given = our block is up): one more option for every bot, "cover" = stand at
--     `cover` (BotBrain.boardCoverSpot: the tip spot behind our block); its area = the read cells within reach of that
--     spot + one extra snapshot cell (index #odds + 1, at `cover`) of mass Bot.CoverClaimMass (the balls our block
--     deflects down on our side), which a bot passes only by running to `cover` by contactAt. A human within reach of
--     `cover` covers it.
-- Returns { [bot id] = odds index } for the bots whose claim is a cell (a bot left on "base" has no reachable cell
-- nobody ahead of it covers, and keeps its spot), the board (TeamIntent.coverage: coverage / overlap), and
-- { [bot id] = `cover` } for the bot whose claim is the block cover (empty without one).
function BotBrain.intentDefence(
	w: World,
	team: string,
	members: { BotView },
	odds: { BotTeam.LaneOdd },
	contactAt: number,
	minP: number,
	cover: Vector3? -- A-159: the block-cover spot (nil = no cover claim)
): ({ [number]: number }, TeamIntent.Board, { [number]: Vector3 })
	local yR = BotBrain.STANDING_Y + 0.2
	local cells: { TeamIntent.Cell } = {}
	local tRs: { number } = {}
	local pRs: { Vector3 } = {}
	local index: { [Vector3]: number } = {}
	for i, o in odds do
		local tR = Trajectory.timeAtHeight(o.traj, yR) or (o.traj.t0 + o.flight)
		cells[i] = { cell = o.cell, p = o.p }
		tRs[i] = tR
		pRs[i] = Trajectory.positionAt(o.traj, tR)
		index[o.cell] = i
	end
	local function ground(p: Vector3): Vector3
		return Vector3.new(p.X, BotBrain.STANDING_Y, p.Z)
	end
	local radius = BotTeam.reach()
	local function near(at: Vector3): { number }
		local out: { number } = {}
		for j, p in pRs do
			if flatDist(p, at) <= radius then
				table.insert(out, j)
			end
		end
		return out
	end
	-- A-159: the block cover as one extra snapshot cell (index #odds + 1) of mass Bot.CoverClaimMass at `cover`
	local coverI: number? = nil
	local coverSpot: Vector3? = nil
	if cover then
		local i = #odds + 1
		local spot = ground(cover)
		coverI, coverSpot = i, spot
		cells[i] = { cell = spot, p = Tune.get("Bot.CoverClaimMass") }
	end
	local board = TeamIntent.new(team)
	TeamIntent.beginAttack(board, 1, TeamIntent.snapshot({ cells = cells, contactAt = contactAt }))
	if coverI then
		-- the board's snapshot's cover cell is the one the gate sees
		local snap = board.snapshot :: TeamIntent.Snapshot
		local c = snap.cells[coverI]
		if c then
			coverSpot = c.cell
			if index[c.cell] == nil then
				index[c.cell] = coverI
			end
		end
	end
	local byId: { [number]: BotView } = {}
	local list: { TeamIntent.Member } = {}
	for _, b in members do
		byId[b.id] = b
		if b.human then
			local area = near(b.pos)
			if coverI and coverSpot and flatDist(b.pos, coverSpot) <= radius then
				table.insert(area, coverI)
			end
			table.insert(list, {
				id = b.id,
				team = team,
				arrival = 0,
				human = true,
				claim = { key = "human", kind = "cover", area = area },
			})
		else
			local options: { TeamIntent.Option } = {}
			local first = math.huge
			for i, o in odds do
				if o.p >= minP then
					table.insert(options, { key = `cell:{i}`, kind = "cover", area = near(pRs[i]) })
					first = math.min(first, arrival(w, b, ground(pRs[i])))
				end
			end
			if coverI and coverSpot then
				local area = near(coverSpot)
				table.insert(area, coverI)
				table.insert(options, { key = "cover", kind = "cover", area = area })
				first = math.min(first, arrival(w, b, coverSpot))
			end
			table.insert(list, { id = b.id, team = team, arrival = first, options = options })
		end
	end
	local reached: { [number]: { [number]: boolean } } = {}
	local function canCover(m: TeamIntent.Member, cell: Vector3, _t: number, _kind: TeamIntent.Kind): boolean
		local i = index[cell]
		local b = byId[m.id]
		if i == nil or b == nil then
			return false
		end
		local mine = reached[m.id]
		if not mine then
			mine = {}
			reached[m.id] = mine
		end
		local hit = mine[i]
		if hit == nil then
			if i == coverI then
				hit = reachW(w, b, coverSpot :: Vector3, contactAt)
			else
				local o = odds[i]
				hit = reachW(w, b, ground(pRs[i]), tRs[i] - 0.1)
					or diveStart(w, b, o.traj, o.traj.t0 + o.flight) ~= nil
			end
			mine[i] = hit
		end
		return hit :: boolean
	end
	local seed = math.floor(contactAt * 60) % 4294967296
	local claims = TeamIntent.pass(board, team, list, w.now, canCover, seed)
	local picks: { [number]: number } = {}
	local covers: { [number]: Vector3 } = {}
	for id, c in claims do
		local b = byId[id]
		if b and not b.human then
			local i = tonumber(string.match(c.key, "^cell:(%d+)$"))
			if i then
				picks[id] = i
			elseif c.key == "cover" and coverSpot then
				covers[id] = coverSpot
			end
		end
	end
	return picks, board, covers
end

-- A-159: the board's block-cover spot for the defending side of `visible`: Config.Bot.Read.TipDepth from the net behind
-- the centre of our block's span (BotTeam.readDefence's "tip" spot with a block), at standing height. nil without a
-- block or with Bot.BoardCover 0.
function BotBrain.boardCoverSpot(visible: BotTeam.VisibleAttack): Vector3?
	if Tune.get("Bot.BoardCover") < 0.5 then
		return nil
	end
	local lo, hi = BotTeam.blockSpan(visible.blockers)
	if lo == nil or hi == nil then
		return nil
	end
	local hw = Court.halfWidth() - 1.5
	return Vector3.new(
		-visible.side * Config.Bot.Read.TipDepth,
		BotBrain.STANDING_Y,
		math.clamp((lo + hi) / 2, -hw, hw)
	)
end

-- R-069 fix 3, pure: match read cells to members. `mass[i]` = cell i's read odds (in the read's order); `cost[i][j]` =
-- member j's arrival at cell i, nil where member j can't make it; `n` = the member count. Returns member -> cell over
-- the pairs only (each member at most one cell, each cell at most one member). The pick, in order: the most read mass
-- covered; then the earliest latest arrival (min-max, T-090 part 9b's matcher); then the least total arrival; then the
-- first in a fixed search order (cells in read order, a cell tries its members in index order before staying unfilled),
-- so the same input gives the same match. A cell nobody makes stays unfilled; so may a member.
function BotBrain.matchCells(
	mass: { number },
	cost: { { [number]: number } },
	n: number
): { [number]: number }
	local k = #mass
	local rest: { number } = table.create(k + 1, 0)
	for i = k, 1, -1 do
		rest[i] = rest[i + 1] + mass[i]
	end
	local EPS = 1e-9
	local best: { [number]: number } = {}
	local bestMass, bestMax, bestSum = -1, math.huge, math.huge
	local cur: { [number]: number } = {}
	local used: { [number]: boolean } = {}
	local function better(m: number, mx: number, s: number): boolean
		if math.abs(m - bestMass) > EPS then
			return m > bestMass
		end
		if math.abs(mx - bestMax) > EPS then
			return mx < bestMax
		end
		return s < bestSum - EPS
	end
	local function go(i: number, m: number, mx: number, s: number)
		if m + rest[i] < bestMass - EPS then
			return -- can't reach the best mass any more
		end
		if i > k then
			if better(m, mx, s) then
				bestMass, bestMax, bestSum = m, mx, s
				best = table.clone(cur)
			end
			return
		end
		for j = 1, n do
			local c = cost[i][j]
			if c and not used[j] then
				used[j] = true
				cur[j] = i
				go(i + 1, m + mass[i], math.max(mx, c), s + c)
				cur[j] = nil
				used[j] = false
			end
		end
		go(i + 1, m, mx, s)
	end
	go(1, 0, -math.huge, 0)
	return best
end

-- T-090 spec 2: at the hitter's take-off each of `team`'s non-blockers reads the open lanes (BotTeam.laneOdds on the
-- VisibleAttack: the predicted contact, the speed the visible jump timing gives, our block) and commits toward the most
-- likely cell of its own area (the cells it reaches first): it runs to the cell's receive point if it gets there in
-- time, else pre-dives (dive pressed so the lunge's box meets the predicted ball, DiveMath / diveTask) when that read
-- is at least Bot.PreDiveMinP likely, else runs toward it. Reads below Bot.CommitMinP leave the bot on its spot.
-- Difficulty < 1 adds Bot.ReadNoise x (1 - d) to every lane score. Returns the tasks and the read (for the log).
function BotBrain.commitDefence(
	w: World,
	team: string,
	hitter: BotView,
	blocking: { [number]: BotTeam.BlockView }? -- our own block by blocker id (nil = the front row at the net, full jump)
): ({ [number]: Task }, { BotTeam.LaneOdd }?)
	local tasks: { [number]: Task } = {}
	local mine: { BotView } = {}
	for _, b in w.bots do
		if b.team == team then
			table.insert(mine, b)
		end
	end
	if #mine ~= 6 then
		return tasks, nil
	end
	local untilT = BotBrain.planEnd(w.plan)
	local tc, contact = BotBrain.predictContact(w.traj, hitter, w.now, untilT)
	if not tc or not contact then
		return tasks, nil
	end
	local side = BotBrain.sideSign(team)
	local d = difficulty(w)
	local blockers: { BotTeam.BlockView } = {}
	local members: { BotView } = {}
	local defs: { BotTeam.Defender } = {}
	local reaction = reactionOf(w)
	for _, b in mine do
		local atNet = math.abs(b.pos.X) <= Config.Block.MaxNetDistance and BotTeam.isFront(positionOf(b))
		local view: BotTeam.BlockView? = if blocking
			then blocking[b.id]
			elseif atNet then BotBrain.blockView(b.pos, side, BotBrain.blockTop(1))
			else nil
		if view then
			table.insert(blockers, view)
		elseif not b.airborne and not b.busy then
			table.insert(members, b)
			table.insert(defs, { pos = b.pos, speed = speedOf(b), delay = reaction })
		end
	end
	local visible = BotTeam.visible({
		side = hitter.side,
		hitter = hitter.pos,
		facing = hitter.facing,
		contact = contact,
		contactAt = tc,
		takeoffAt = w.now,
		speedPower = TouchMath.spikeSpeed(TouchMath.spikeCharge(tc - w.now)) / Tune.get("Spike.MaxSpeed"),
		blockers = blockers,
	})
	local readNoise = if d < 1
		then function(_cell: Vector3): number
			return BotBrain.range(w.rng, -1, 1) * Tune.get("Bot.ReadNoise") * (1 - d)
		end
		else nil
	local board = Tune.get("Bot.IntentBoard") >= 0.5
	local odds: { BotTeam.LaneOdd }
	local memo: IntentMemo? = nil
	if board then
		-- A-107: the defenders now, a fresh board; the memo keeps only R-144's base tasks
		odds = BotTeam.laneOdds(visible, visible.blockers, defs, nil, readNoise)
		memo = baseMemo(w, team)
	else
		odds = BotTeam.laneOdds(visible, visible.blockers, defs, nil, readNoise)
	end
	local yR = BotBrain.STANDING_Y + 0.2
	local chosen: { [number]: BotTeam.LaneOdd } = {}
	local points: { [BotTeam.LaneOdd]: { t: number, p: Vector3 } } = {}
	-- T-097 part 2: with Bot.IntentBoard 1 the commit cells come from the team's auction (BotBrain.intentDefence) on
	-- this read, on a fresh board.
	local covers: { [number]: Vector3 } = {}
	if board then
		local cover = BotBrain.boardCoverSpot(visible) -- A-159
		local picks: { [number]: number }, _board: TeamIntent.Board
		picks, _board, covers =
			BotBrain.intentDefence(w, team, members, odds, tc, Config.Bot.CommitMinP, cover)
		for id, i in picks do
			local o = odds[i]
			local tR = Trajectory.timeAtHeight(o.traj, yR) or (o.traj.t0 + o.flight)
			points[o] = { t = tR, p = Trajectory.positionAt(o.traj, tR) }
			chosen[id] = o
		end
		if memo and w.prev then
			-- R-144: a member with no pick at the commit leaves its old intent spot for the planner's task
			local prev = w.prev :: { [number]: Task }
			for _, b in members do
				if picks[b.id] == nil and not covers[b.id] and not b.human then
					local t = lostClaimTask(memo, b.id, prev[b.id], side, w.now)
					if t then
						tasks[b.id] = t
					end
				end
			end
		end
	end
	-- R-069 fix 3 (board 0, Bot.CommitMatch 1): the cells go to the members by BotBrain.matchCells (most read mass
	-- covered, then the earliest latest arrival), a pair only where the member makes the cell (a run by its receive
	-- time - 0.1, or a pre-dive); an unreachable cell stays unfilled. 0 = each cell's nearest member, if still free.
	-- A-194 variant (b), Bot.CommitMatch 2: the match sees run pairs only (no pre-dive inside it), then each cell it left
	-- unfilled (read order) goes through the flag-0 rule unchanged: its nearest member takes it if still free, and runs
	-- or pre-dives exactly as at flag 0.
	local mode = Tune.get("Bot.CommitMatch")
	local matched = not board and mode >= 0.5
	local runOnly = matched and mode >= 1.5
	local leftover: { [number]: boolean } = {}
	local dives: { [number]: { [BotTeam.LaneOdd]: Task } } = {}
	if matched then
		local cells: { BotTeam.LaneOdd } = {}
		for _, o in odds do
			if o.p < Config.Bot.CommitMinP then
				break
			end
			local tR = Trajectory.timeAtHeight(o.traj, yR) or (o.traj.t0 + o.flight)
			points[o] = { t = tR, p = Trajectory.positionAt(o.traj, tR) }
			table.insert(cells, o)
		end
		local mass: { number } = {}
		local cost: { { [number]: number } } = {}
		for i, o in cells do
			mass[i] = o.p
			cost[i] = {}
			local at = points[o]
			local goal = Vector3.new(at.p.X, BotBrain.STANDING_Y, at.p.Z)
			for j, b in members do
				local runs = reachW(w, b, goal, at.t - 0.1)
				local dive = if runs or b.human or runOnly then nil else BotBrain.preDive(w, b, o)
				if dive then
					dives[b.id] = dives[b.id] or {}
					dives[b.id][o] = dive
				end
				if runs or dive then
					cost[i][j] = arrival(w, b, goal)
				end
			end
		end
		local filled: { [number]: boolean } = {}
		for j, i in BotBrain.matchCells(mass, cost, #members) do
			chosen[members[j].id] = cells[i]
			filled[i] = true
		end
		if runOnly then
			for i, o in cells do
				if not filled[i] then
					local pR = points[o].p
					local owner: BotView? = nil
					local ownerT = math.huge
					for _, b in members do
						local a = arrival(w, b, pR)
						if a < ownerT then
							owner, ownerT = b, a
						end
					end
					if owner and not chosen[owner.id] then
						chosen[owner.id] = o
						leftover[owner.id] = true
					end
				end
			end
		end
	end
	for _, o in (if board or matched then {} else odds) :: { BotTeam.LaneOdd } do
		if o.p < Config.Bot.CommitMinP then
			break
		end
		local tEnd = o.traj.t0 + o.flight
		local tR = Trajectory.timeAtHeight(o.traj, yR) or tEnd
		local pR = Trajectory.positionAt(o.traj, tR)
		points[o] = { t = tR, p = pR }
		local owner: BotView? = nil
		local ownerT = math.huge
		for _, b in members do
			local a = arrival(w, b, pR)
			if a < ownerT then
				owner, ownerT = b, a
			end
		end
		if owner and not chosen[owner.id] then
			chosen[owner.id] = o
		end
	end
	-- A-159 (board 1, Bot.BoardPreDiveOwner 1): a claimer pre-dives only when it is its cell's earliest-arriving member
	-- (board 0's owner: arrival to the receive point; a tie counts as owner); anyone else runs toward the cell.
	local ownerOnly = board and Tune.get("Bot.BoardPreDiveOwner") >= 0.5
	local function owns(b: BotView, o: BotTeam.LaneOdd): boolean
		local pR = points[o].p
		local own = arrival(w, b, pR)
		for _, other in members do
			if other ~= b and arrival(w, other, pR) < own then
				return false
			end
		end
		return true
	end
	for _, b in members do
		local o = chosen[b.id]
		local spot = covers[b.id]
		if spot then
			-- A-159: the block cover claim runs to its spot by the contact (defence "tip")
			local run = baseTaskAt(spot, side, w.now)
			run.goalAt = tc
			run.defence = "tip"
			tasks[b.id] = run
		elseif o then
			local at = points[o]
			local goal = Vector3.new(at.p.X, BotBrain.STANDING_Y, at.p.Z)
			local dive = if leftover[b.id]
				then BotBrain.preDive(w, b, o)
				elseif matched then (dives[b.id] or {})[o]
				elseif ownerOnly and not owns(b, o) then nil
				else BotBrain.preDive(w, b, o)
			if dive then
				tasks[b.id] = dive
			else
				local run = baseTaskAt(goal, side, w.now)
				run.goalAt = at.t - 0.1
				run.defence = "commit"
				tasks[b.id] = run
			end
		end
	end
	local audit = w.intentAudit
	if audit then
		-- T-097 part 2 metrics (recording only, no rng): the same rule for the board and for T-090's commit.
		local spots: { [number]: Vector3 } = {}
		for _, b in members do
			local t = tasks[b.id]
			spots[b.id] = if t then t.goal else b.pos
		end
		local coverage, overlap = BotBrain.defenceCoverage(w, members, odds, spots)
		audit.team = team
		audit.hitter = hitter.id
		audit.board = board
		audit.coverage = coverage
		audit.overlap = overlap
		audit.blockers = #blockers
		audit.defenders = #members
		if audit.wantCells then
			BotBrain.auditReadCells(w, audit, visible, members, odds, chosen, spots)
		end
	end
	return tasks, odds
end

-- A-124 (a), recording only (MatchSim seamAudit / tools/match_record seamaudit=1; no rng, nothing feeds back): the
-- take-off read in full, for tools/line_defence's seam cause table. `audit.cells` = every read-grid cell of the visible
-- spike that has a path (laneOdds' own buildSpikeTo call), each { X, Z, p (its odds mass; 0 = not in the read),
-- shadowed (1 = BotTeam.pathBlocked dropped it), receive X, receive Z, reach mask }. The receive point is where its path
-- comes down through standing height + 0.2 (intentDefence's); bit k - 1 of the mask = members[k] passes the reach gate
-- there (a bot: reachW by the ball's time - 0.1 or BotBrain.auditDiveReach (T-204: the dive search at DiveSearch >= 1,
-- diveStart at 0); a human: within BotTeam.reach() of where it stands).
-- `audit.members` = each member { id, X, Z (where it stands), spot X, spot Z (`spots`), claimed cell (index into
-- audit.cells; 0 = none), 1 = human }.
function BotBrain.auditReadCells(
	w: World,
	audit: { [string]: any },
	visible: BotTeam.VisibleAttack,
	members: { BotView },
	odds: { BotTeam.LaneOdd },
	chosen: { [number]: BotTeam.LaneOdd },
	spots: { [number]: Vector3 }
)
	local function r2(x: number): number
		return math.floor(x * 100 + 0.5) / 100
	end
	local function key(c: Vector3): string
		return `{c.X},{c.Z}`
	end
	local yR = BotBrain.STANDING_Y + 0.2
	local radius = BotTeam.reach()
	local mass: { [string]: number } = {}
	for _, o in odds do
		mass[key(o.cell)] = o.p
	end
	local cells: { { number } } = {}
	local index: { [string]: number } = {}
	for _, cell in BotTeam.targetCells(visible.side, Config.Bot.ReadCell) do
		local traj, _, flight =
			TouchMath.buildSpikeTo(visible.contact, cell, visible.speedPower, visible.side, visible.contactAt)
		if traj and flight then
			local tR = Trajectory.timeAtHeight(traj, yR) or (traj.t0 + flight)
			local pR = Trajectory.positionAt(traj, tR)
			local ground = Vector3.new(pR.X, BotBrain.STANDING_Y, pR.Z)
			local mask = 0
			for k, b in members do
				local ok = if b.human
					then flatDist(b.pos, pR) <= radius
					else reachW(w, b, ground, tR - 0.1) or BotBrain.auditDiveReach(
						w,
						b,
						traj,
						traj.t0 + flight
					)
				if ok then
					mask += 2 ^ (k - 1)
				end
			end
			table.insert(cells, {
				r2(cell.X),
				r2(cell.Z),
				math.floor((mass[key(cell)] or 0) * 1e5 + 0.5) / 1e5,
				if BotTeam.pathBlocked(traj, visible.blockers) then 1 else 0,
				r2(pR.X),
				r2(pR.Z),
				mask,
			})
			index[key(cell)] = #cells
		end
	end
	local list: { { number } } = {}
	for _, b in members do
		local spot = spots[b.id] or b.pos
		local o = chosen[b.id]
		table.insert(list, {
			b.id,
			r2(b.pos.X),
			r2(b.pos.Z),
			r2(spot.X),
			r2(spot.Z),
			if o then index[key(o.cell)] or 0 else 0,
			if b.human then 1 else 0,
		})
	end
	audit.cells = cells
	audit.members = list
end

-- T-097 part 2: the defence's coverage of a lane read (the acceptance metric, one rule for every arm). A member covers
-- a cell when the cell's receive point (its spike path through standing height + 0.2) is within BotTeam.reach() of the
-- member's spot (`spots[id]`: a bot's committed goal or where it stands) AND, for a bot, the reach gate holds: it runs
-- to that receive point by the ball's time there - 0.1 (reachW) or a dive on the cell's path makes it
-- (BotBrain.auditDiveReach, T-204: the dive search at DiveSearch >= 1, diveStart at 0; no rng).
-- A human covers what is within reach of its spot (visible state). Returns (coverage, overlap): the share of the read's
-- odds mass covered by at least one member, and the share of the covered mass covered by two or more.
function BotBrain.defenceCoverage(
	w: World,
	members: { BotView },
	odds: { BotTeam.LaneOdd },
	spots: { [number]: Vector3 }
): (number, number)
	local yR = BotBrain.STANDING_Y + 0.2
	local radius = BotTeam.reach()
	local total, cov, over = 0, 0, 0
	for _, o in odds do
		local tR = Trajectory.timeAtHeight(o.traj, yR) or (o.traj.t0 + o.flight)
		local pR = Trajectory.positionAt(o.traj, tR)
		local ground = Vector3.new(pR.X, BotBrain.STANDING_Y, pR.Z)
		local n = 0
		for _, b in members do
			local spot = spots[b.id] or b.pos
			if
				flatDist(spot, pR) <= radius
				and (
					b.human
					or reachW(w, b, ground, tR - 0.1)
					or BotBrain.auditDiveReach(w, b, o.traj, o.traj.t0 + o.flight)
				)
			then
				n += 1
			end
		end
		total += o.p
		if n >= 1 then
			cov += o.p
		end
		if n >= 2 then
			over += o.p
		end
	end
	if total <= 0 then
		return 0, 0
	end
	return cov / total, if cov > 0 then over / cov else 0
end

-- The serve task: floater or jump serve, tossed 0.3..1.2 s after the rally starts.
-- T-083: with `receivers` (the opponents' flat positions) the floater aims at the seam: of a yaw / pitch grid, the
-- landing (TouchMath.serveTarget, inside the lines) farthest in time from every receiver; the difficulty's aim error
-- on top. Without receivers (BotService) the aim is T-081's random one. A jump serve's aim is chosen at the contact
-- (MatchSim: BotBrain.attackAim against the receivers).
-- (T-102's serve with intent, Bot.ServeIntent, is deleted: T-171.6 / A-173.)
function BotBrain.serveTask(
	r: Rng,
	side: number,
	now: number,
	spot: Vector3,
	receivers: { BotTeam.Defender }?,
	level: number?
): Task
	local jump = BotBrain.chance(r, 0.5)
	local facing = BotBrain.netFacing(side)
	local aim =
		TouchMath.rotateYaw(BotBrain.pitched(facing, BotBrain.range(r, 0, 35)), BotBrain.range(r, -25, 25))
	if receivers and #receivers > 0 then
		local d = math.clamp(level or Tune.get("Bot.Difficulty"), 0, 1)
		local root = CFrame.lookAt(spot, spot + facing)
		local contact = TouchMath.serveHand(root, 1)
		local inset = Config.Bot.TargetInset
		local best = -math.huge
		for pitch = 0, 35, 5 do
			for yaw = -25, 25, 2.5 do
				local a = TouchMath.rotateYaw(BotBrain.pitched(facing, pitch), yaw)
				local target = TouchMath.serveTarget(contact, a, facing, side, 1)
				local inside = math.abs(target.X) <= Court.halfLength() - inset
					and math.abs(target.Z) <= Court.halfWidth() - inset
				if inside then
					local score = BotTeam.reachTime(receivers, target)
					if score > best then
						best, aim = score, a
					end
				end
			end
		end
		aim = TouchMath.rotateYaw(aim, BotBrain.range(r, -3, 3) * (1 - d))
	end
	local tossAt = now + BotBrain.range(r, 0.3, 1.2)
	return {
		kind = "serve",
		goal = spot,
		goalAt = now,
		facing = facing,
		style = if jump then "jump" else "floater",
		tossAt = tossAt,
		aim = aim,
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
	local margin = 0.3 + 3 * w.dt * Tune.get("Movement.SprintSpeed")
	local a = BotBrain.planAttack(b, toss, w.now - BotLimits.reaction(), untilT, facing, true, true, margin)
	if not a then
		return nil
	end
	local t = attackTask(w, b, a, facing, false)
	t.kind = "jumpserve"
	return t
end

-- R-176: test-only handles on the Set replan's local fast paths (tests/PlannerSpeed checks them against the code they
-- replaced). Never read by game code.
BotBrain._r176ForTests = {
	contactTau = contactTau,
	scanBall = scanBall,
	readScan = readScan,
	setScanMemo = function(traj: Trajectory.Trajectory?)
		scanMemo = if traj then { traj = traj, pos = {} } else nil
	end,
	attackCtx = attackCtx,
	blockTops = blockTops,
	blockTopWith = blockTopWith,
}

return BotBrain
