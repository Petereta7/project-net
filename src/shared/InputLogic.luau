--!strict
-- InputLogic (T-072): the press / release / transition decisions of ActionController and CharacterController as pure
-- code, so tests/InputWindows.spec.luau (and tools/input_windows.luau) can drive them frame by frame through every
-- input x state-transition window (−3 … +3 frames) and flag dropped / doubled / wrong actions.
--
-- Touch input (ActionController): one mutable `State` per local character. `onInput`, `onTakeoff` and `step` update
-- it and return the effects the controller must carry out (send a toss, fire / arm a touch, play a pose, log):
--   "TossJump" | "TossFloater"   serve toss request (T-049 / T-048)
--   "TryServe"                    floater hit press (T-048: hit now or arm Serve.BufferTime)
--   "ReceiveStart"                receive charge started (drop an armed receive)
--   "ReceiveRelease"              receive charge released (fire now or arm)
--   "SpikeStart"                  spike charge started in the air (drop an armed spike)
--   "SpikeStartTakeoffPress"      R-029: press inside our take-off frames, charge starts now with the take-off grace
--   "SpikeFromTakeoff"            T-052: LMB held from the ground, charge starts at the take-off clock
--   "SpikeRelease"                swing (Spike / Feint one-shot), fire now or arm; spikeChargeStart / spikeFeint
--                                 still hold the released charge's values
--   "SpikeCancel"                 landed during the charge (no swing)
--   "Feint"                       RMB turned the running charge into a feint
--   "SetStart"                    T-096 part 2: F / R pressed, the set charge starts (drop an armed set); setBack = R
--   "SetRelease"                  T-096 part 2: the key that started the charge was released; fire now or arm
--                                 (setChargeStart / setBack still hold the released charge's values)
--   "SetCancel"                   T-096 part 2: the dive's hit window closed while charging / armed (no set)
--   "DiveResume"                  the dive ended; held RMB / LMB count again (T-072)
--   "ReceiveCancel"               T-255 part C (1c): the Space press ended the stance during a receive charge (no touch)
--   "ReceiveZero" | "SetZero"     T-255 part C (1d): released at 0 charge: nothing is sent or armed
--
-- T-072 fixes (each found by the window harness, see STATUS):
--   (a) LMB pressed 1–3 frames before RMB on the ground (or held through a landing / dive end into the stance) now
--       charges the receive: in the stance, an LMB held since the ground that no ground action used starts the
--       receive charge (`step`), as the GDD says "holding PrimaryHit charges".
--   (b) An LMB press inside our own take-off frames (R-029 window) is a spike even when RMB is held: the stance needs
--       the feet on the floor and not inside our released jump (`inStance`), so it no longer starts a receive charge
--       that the take-off silently drops.
--   (c) A spike charge the landing cancels while LMB is still held becomes a held-from-the-ground press (charges at
--       our next take-off, or the receive in the stance via (a)) instead of a dead held button.
--   (d) The dive end re-reads held RMB (block intent) and LMB (held from the ground); they were cleared at the dive
--       start and a held button never sends a new press.
--   (e) CharacterController: Jump pressed in the air / during a dive / while recharging / inside our own take-off
--       frames is remembered while held (`jumpResumes`): the charge starts the first frame a charge may start
--       (landing, dive end, Recharge up). Before, holding Space into a landing did nothing at all, and a second press
--       in the take-off frames started a second ground charge (double jump).
--   (f) CharacterController: Dive pressed inside our own take-off frames is an air press (queued for Dive.LandBuffer)
--       instead of a dive while the jump launches (`diveDecision`).
--
-- T-096 part 2 (GDD 3.5 set charge, "total freedom"): hold F / R to charge 0 -> 1 over Set.ChargeTime, release to set
-- (a tap = charge ~0, the low "1"). T-255 part C (1a): the other set key while charging restarts the charge at 0 in its
-- direction (was: ignored); only the key that started the running charge sets on its release.
-- A release outside the set box arms the set for Set.BufferTime (`bufferStep`, the receive / spike buffer rule).
-- Sets work in every state: on the ground, in the air and **diving** — a set press is accepted while our dive's hit
-- window is open and unused (`env.diveSetOpen`, DiveMath.divingSet), a charge started before the dive carries into it,
-- and a running / armed set holds the dive's automatic pop back (`setHoldsDive`): the player chose to set. When the
-- window closes (recovery) a running charge or armed set is cancelled ("SetCancel").
--
-- R-032: presses in the recovery stay locked (T-024), except a set pressed within Dive.PressCarry of the dive end
-- (`env.diveRemaining`): it is remembered (`carrySet`, last press wins) and starts on the "DiveResume" frame ("SetStart"
-- there, the charge counted from that frame). If its key was already released, "SetRelease" follows in the same frame
-- (a tap = charge ~0). Before, a set pressed 1-3 frames before the dive end was silently lost while one a frame later
-- charged.

local Config = require("./Config")
local SelfToss = require("./SelfToss")
local TouchMath = require("./TouchMath")

local InputLogic = {}

-- What the controllers read from the world this frame.
export type Env = {
	now: number, -- os.clock
	airborne: boolean, -- Humanoid.FloorMaterial == Air
	holdingServe: boolean, -- character attribute NetServeHold
	ownTossLive: boolean, -- the drawn ball is our own floater toss
	diving: boolean, -- DiveMath.busy for our dive
	primaryDown: boolean, -- InputController:IsDown("PrimaryHit")
	bumpDown: boolean, -- InputController:IsDown("BumpStance")
	grace: number, -- Spike.TakeoffGrace
	tossLandBuffer: number, -- Serve.TossLandBuffer (R-033)
	-- T-096 part 2: our dive's hit window is open and its touch unused (DiveMath.divingSet); nil = false
	diveSetOpen: boolean?,
	-- R-127: Serve.TossEchoTimeout (nil = the Config value)
	tossEchoTimeout: number?,
	-- R-032: seconds until our dive ends (DiveMath.remaining; 0 / nil when not diving)
	diveRemaining: number?,
	-- R-032: Dive.PressCarry (nil = the Config value)
	pressCarry: number?,
	-- T-134: we hold the B practice ball (BallRenderer:IsPracticeHold); nil = false
	practiceHold: boolean?,
	-- T-255 part C (1c): our jump charge runs (CharacterController's Space hold): no bump stance from the Space press on
	-- (the take-off frames and the air already count as no stance through pressIsAir); nil = false
	jumpCharging: boolean?,
}

-- T-096 part 2: a released set waiting for the ball to enter the set box (os.clock times).
export type ArmedSet = { expires: number, releasedAt: number, charge: number, back: boolean }

export type State = {
	spikeCharging: boolean,
	spikeChargeStart: number,
	spikeFeint: boolean,
	-- T-052: os.clock of the take-off that started the charge (nil = started in the air), airborne since?
	spikeTakeoffAt: number?,
	spikeBeenAirborne: boolean,
	receiveCharging: boolean,
	receiveChargeStart: number,
	-- T-052: LMB went down on the ground and is still held / it was used by a ground action.
	lmbHeldFromGround: boolean,
	lmbConsumed: boolean,
	-- R-029: os.clock of our last own jump release (nil = none / landed since), airborne since?
	jumpReleasedAt: number?,
	jumpBeenAirborne: boolean,
	blockHeld: boolean, -- T-023
	tossRmbHeld: boolean, -- T-049
	wasDiving: boolean, -- T-072 (d)
	-- R-033 Fix 1: a toss pressed in the air while holding the serve ball (last press wins), fired on touchdown.
	pendingToss: { kind: "Floater" | "Jump", at: number }?,
	-- T-096 part 2: the set charge (F / R held), which key started it, and the armed release.
	setCharging: boolean,
	setChargeStart: number,
	setBack: boolean,
	armedSet: ArmedSet?,
	-- R-127: os.clock of the toss we sent and its kind, until the server's echo (NetServeHold false) is seen or
	-- Serve.TossEchoTimeout passes. Inside that latch we no longer hold the ball, whatever the attribute says.
	tossSentAt: number?,
	-- R-132: os.clock of the floater toss we sent, kept past the echo until our toss is drawn (env.ownTossLive) or
	-- Serve.TossEchoTimeout passes. The server's TakeBall (attribute) and SetTrajectory (remote) can reach us on different
	-- frames (class K), so a press between the echo and the drawn toss must still arm the hit.
	floaterSentAt: number?,
	-- R-032: a set pressed within Dive.PressCarry of the dive end, started on the DiveResume frame; `released` = its key
	-- went up before that.
	carrySet: { back: boolean, released: boolean }?,
	-- T-134: LMB charging a practice-ball toss (pressed on the ground while holding it) and its os.clock start.
	practiceCharging: boolean,
	practiceChargeStart: number,
	-- T-134: the charge the last "PracticeToss" released with (SelfToss.charge of the held time at the release).
	practiceTossCharge: number,
}

function InputLogic.new(): State
	return {
		spikeCharging = false,
		spikeChargeStart = 0,
		spikeFeint = false,
		spikeTakeoffAt = nil,
		spikeBeenAirborne = true,
		receiveCharging = false,
		receiveChargeStart = 0,
		lmbHeldFromGround = false,
		lmbConsumed = false,
		jumpReleasedAt = nil,
		jumpBeenAirborne = false,
		blockHeld = false,
		tossRmbHeld = false,
		wasDiving = false,
		pendingToss = nil,
		setCharging = false,
		setChargeStart = 0,
		setBack = false,
		armedSet = nil,
		practiceCharging = false,
		practiceChargeStart = 0,
		practiceTossCharge = 0,
	}
end

-- CharacterAdded: everything back to idle.
function InputLogic.reset(s: State)
	for k, v in InputLogic.new() :: any do
		(s :: any)[k] = v
	end
	s.jumpReleasedAt = nil
	s.spikeTakeoffAt = nil
	s.pendingToss = nil
	s.armedSet = nil
	s.tossSentAt = nil
	s.floaterSentAt = nil
	s.carrySet = nil
end

-- R-032: is a set press while diving (outside the hit window) close enough to the dive end to carry over it?
function InputLogic.setPressCarries(env: Env): boolean
	local remaining = env.diveRemaining or 0
	local carry = env.pressCarry or Config.Dive.PressCarry
	return remaining > 0 and remaining <= carry + 1e-9
end

-- R-127: the toss echo latch. NetServeHold only turns false when the server takes the ball (one round trip after the
-- toss press); until then, or Serve.TossEchoTimeout (a toss the server refused silently gives the hold back), a toss
-- we sent means we don't hold the ball.
local function echoTimeout(env: Env): number
	return env.tossEchoTimeout or Config.Serve.TossEchoTimeout
end

function InputLogic.tossLatched(s: State, env: Env): boolean
	local at = s.tossSentAt
	return at ~= nil and env.now - at < echoTimeout(env)
end

-- R-127: the effective hold: the attribute, unless a toss we sent is still waiting for its echo.
function InputLogic.holdsServe(s: State, env: Env): boolean
	return env.holdingServe and not InputLogic.tossLatched(s, env)
end

-- R-132: a floater toss we sent that isn't drawn yet: a ground LMB press now arms the hit (TryServe), whatever order
-- the echo and the drawn toss arrive in. Survives the echo; ends when the toss is drawn or on the timeout.
function InputLogic.floaterPending(s: State, env: Env): boolean
	local at = s.floaterSentAt
	return at ~= nil and not env.ownTossLive and env.now - at < echoTimeout(env)
end

-- R-127: the hold latch clears once the echo is seen (the attribute false) or on the timeout.
-- R-132: the floater kind clears only when our toss is drawn or on the timeout (or reset), not on the echo.
local function refreshLatch(s: State, env: Env)
	if s.tossSentAt and (not env.holdingServe or not InputLogic.tossLatched(s, env)) then
		s.tossSentAt = nil
	end
	local at = s.floaterSentAt
	if at and (env.ownTossLive or env.now - at >= echoTimeout(env)) then
		s.floaterSentAt = nil
	end
end

local function sentToss(s: State, kind: "Floater" | "Jump", now: number)
	s.tossSentAt = now
	s.floaterSentAt = if kind == "Floater" then now else nil
end

-- T-134: the running practice-toss charge at os.clock `now` (SelfToss.charge of the held time; 0 when none runs; the
-- HUD charge bar).
function InputLogic.practiceChargeAt(s: State, now: number): number
	if not s.practiceCharging then
		return 0
	end
	return SelfToss.charge(now - s.practiceChargeStart)
end

-- R-240 item 3 (class D, the practice mode change exit): a running toss charge whose practice ball went away (a server
-- path ended the practice, a respawn, our serve given) is dropped on that frame: no toss (the release is a no-op anyway)
-- and the HUD's charge bar goes off at once instead of filling until the release. Read by `step` every frame.
function InputLogic.practiceChargeLost(s: State, env: Env): boolean
	return s.practiceCharging and env.practiceHold ~= true
end

-- T-096 part 2: the running set charge at os.clock `now` (TouchMath.setCharge of the held time; 0 when none runs).
function InputLogic.setChargeAt(s: State, now: number): number
	return if s.setCharging then TouchMath.setCharge(now - s.setChargeStart) else 0
end

-- T-096 part 2: a set charge runs or a released set is armed. While this is true the dive's automatic pop is held
-- back (a diving set replaces it, like the server's MarkDiveTouched).
function InputLogic.setHoldsDive(s: State): boolean
	return s.setCharging or s.armedSet ~= nil
end

-- T-096 part 2: arm a released set that missed the box (ActionController, after "SetRelease").
function InputLogic.armSet(s: State, now: number, charge: number, back: boolean, bufferTime: number)
	s.armedSet = { expires = now + bufferTime, releasedAt = now, charge = charge, back = back }
end

-- R-098: which armed buffers our own sent touch of `kind` clears. After our own Receive / Set / Spike / Feint / Dive is
-- sent, the drawn ball is that touch: an armed release of another kind (Receive / Set / Spike 0.5 s, T-179) would fire
-- into it once it crosses that box, and after Net.OwnRetouchGuard the server faults it DoubleTouch. So every armed
-- buffer goes. A Block clears nothing (a touch after our own block is legal, R-086 exempts it), nor does a Serve (the
-- serve hit isn't a touch on a live rally ball) or anything else; the serve toss buffer (armedServe) is never listed.
export type Disarm = { Receive: boolean, Set: boolean, Spike: boolean }

local DISARM_ALL: Disarm = table.freeze({ Receive = true, Set = true, Spike = true })
local DISARM_NONE: Disarm = table.freeze({ Receive = false, Set = false, Spike = false })
local DISARMING_KINDS = table.freeze({ Receive = true, Set = true, Spike = true, Feint = true, Dive = true })

function InputLogic.disarmOnOwnTouch(kind: string): Disarm
	return if DISARMING_KINDS[kind] then DISARM_ALL else DISARM_NONE
end

-- R-100: the armed buffers, by kind (ActionController's armedReceive / st.armedSet / armedSpike records; only
-- `expires` is read here). `saved` = what our own touch's disarm cleared, `current` = what is armed now.
export type Buffers =
	{ Receive: { expires: number }?, Set: { expires: number }?, Spike: { expires: number }? }

local BUFFER_KINDS = table.freeze({ "Receive", "Set", "Spike" })

-- R-100: the server rejected the own touch whose send disarmed `saved`. The ball was never touched, so each saved
-- buffer comes back if it is still live (`expires` after `now`, same clock as the buffers) and its slot is empty
-- (a newer press since the disarm is kept, never overwritten). Returns the records to put back, by kind.
function InputLogic.restoreOnReject(saved: Buffers, current: Buffers, now: number): Buffers
	local out: Buffers = {}
	for _, kind in BUFFER_KINDS do
		local rec = (saved :: any)[kind]
		if rec and (current :: any)[kind] == nil and rec.expires > now then
			(out :: any)[kind] = rec
		end
	end
	return out
end

-- T-021 / T-096 part 2: one frame of an armed release (receive / set / spike rule). `fraction` = where along this
-- frame's drawn-ball sweep it entered the box (nil = not in it); the entry time is interpolated over
-- [max(frameStart, releasedAt), t]. Returns ("fire", enteredAt) when it entered by `expires`, ("expire", nil) once
-- `t` is past `expires`, else (nil, nil) = keep waiting.
function InputLogic.bufferStep(
	releasedAt: number,
	expires: number,
	t: number,
	frameStart: number,
	fraction: number?
): (string?, number?)
	local from = math.max(frameStart, releasedAt)
	local enteredAt = if fraction then from + (t - from) * fraction else nil
	if enteredAt and enteredAt <= expires + 1e-9 then
		return "fire", enteredAt
	elseif t > expires then
		return "expire", nil
	end
	return nil, nil
end

-- R-029 / T-072: on the floor but inside our own released jump (the frames between the release and the root leaving
-- the floor): released, not airborne since, at most `grace` s ago. A walk-off has no release.
function InputLogic.insideOwnTakeoff(
	releasedAt: number?,
	beenAirborne: boolean,
	airborne: boolean,
	now: number,
	grace: number
): boolean
	if airborne or releasedAt == nil or beenAirborne then
		return false
	end
	local since = now - releasedAt
	return since >= 0 and since <= grace
end

local function landed(s: State, env: Env): boolean
	return s.jumpBeenAirborne and not env.airborne
end

-- R-029: is a PrimaryHit press an air press right now?
function InputLogic.pressIsAir(s: State, env: Env): boolean
	return TouchMath.spikePressKind(env.airborne, s.jumpReleasedAt, env.now, env.grace, landed(s, env))
		== "air"
end

-- T-015 bump stance: RMB held on the floor (not a jump-toss RMB). T-072 (b): not inside our own take-off frames.
-- T-255 part C (1c, SPIKED): not while our jump charge runs either, so the stance is off from the Space press until the
-- landing and comes back on the landing frame if RMB is still held.
function InputLogic.inStance(s: State, env: Env): boolean
	return env.bumpDown and not s.tossRmbHeld and not env.jumpCharging and not InputLogic.pressIsAir(s, env)
end

-- T-255 part C (1d, SPIKED: a meter released at 0 sends nothing): does a set / receive released with `charge` touch or
-- arm? Only above 0. A tap held for a frame still sets / receives low (GDD 3.5 "a tap = the low 1"); only a release on
-- the press's own instant does nothing.
function InputLogic.releaseActs(charge: number): boolean
	return charge > 0
end

local function startSpike(s: State, takeoffAt: number?, now: number)
	s.spikeCharging = true
	s.spikeChargeStart = takeoffAt or now
	s.spikeFeint = false
	s.spikeTakeoffAt = takeoffAt
	s.spikeBeenAirborne = takeoffAt == nil
end

local function startReceive(s: State, now: number)
	s.receiveCharging = true
	s.receiveChargeStart = now
	s.lmbHeldFromGround, s.lmbConsumed = true, true
end

-- T-052: does the floor cancel the running charge / armed release this frame (TouchMath.spikeLandingCancels)?
-- Notes "airborne since the take-off" as a side effect (idempotent within a frame).
function InputLogic.spikeFloorCancels(s: State, env: Env): boolean
	if env.airborne then
		s.spikeBeenAirborne = true
	end
	return TouchMath.spikeLandingCancels(
		env.airborne,
		s.spikeBeenAirborne,
		if s.spikeTakeoffAt then env.now - s.spikeTakeoffAt else nil,
		env.grace
	)
end

-- An action went down / up (InputController.Changed). Presses during a dive are ignored; releases still clear state.
function InputLogic.onInput(s: State, action: string, isDown: boolean, env: Env): { string }
	local setKey = action == "SetForward" or action == "SetBackward"
	if setKey and s.carrySet then -- R-032: a carried set waits for the dive end
		local back = action == "SetBackward"
		if isDown and env.diving then
			s.carrySet = { back = back, released = false } -- last press wins
			return {}
		elseif not isDown and s.carrySet.back == back then
			s.carrySet.released = true
			return {}
		elseif isDown then
			s.carrySet = nil -- a press after the dive end (before this frame's resume) is a normal set: it wins
		end
	end
	if isDown and env.diving and not (setKey and env.diveSetOpen) then -- T-096 part 2: diving sets
		if setKey and not s.setCharging and InputLogic.setPressCarries(env) then
			s.carrySet = { back = action == "SetBackward", released = false }
		end
		return {}
	end
	refreshLatch(s, env)
	-- T-134: the practice ball in the hand. A ground LMB press starts the toss charge, its release tosses
	-- ("PracticeToss", charge = practiceChargeAt). An air press does nothing (the toss is from the ground, like the
	-- floater). A release after the ball went away (second B, a rally) tosses nothing and touches nothing.
	if action == "PrimaryHit" and (env.practiceHold or s.practiceCharging) then
		s.lmbHeldFromGround = false
		if isDown then
			if env.practiceHold and not env.airborne then
				s.practiceCharging, s.practiceChargeStart = true, env.now
				return { "PracticeChargeStart" }
			end
			return {}
		end
		local was = s.practiceCharging
		s.practiceCharging = false
		if was and env.practiceHold then
			s.practiceTossCharge = SelfToss.charge(env.now - s.practiceChargeStart)
			return { "PracticeToss" }
		end
		return {}
	end
	local holds = InputLogic.holdsServe(s, env)
	-- R-033 Fix 1: while holding the serve ball there is no live ball to spike or block, so a toss press in the air
	-- is remembered and fires on the touchdown frame (`step`), within Serve.TossLandBuffer.
	if isDown and env.airborne and holds and (action == "PrimaryHit" or action == "BumpStance") then
		s.pendingToss = { kind = if action == "BumpStance" then "Jump" else "Floater", at = env.now }
		if action == "PrimaryHit" then
			s.lmbHeldFromGround = false
		end
		return {}
	end
	if action == "BumpStance" and isDown and not env.airborne and holds then
		s.tossRmbHeld = true
		sentToss(s, "Jump", env.now)
		return { "TossJump" }
	end
	if action == "BumpStance" and isDown and not env.airborne then
		s.lmbConsumed = true -- T-052: a held LMB that entered the bump stance is a receive, not a spike
	end
	if action == "PrimaryHit" then
		if isDown and not env.airborne and holds then
			s.lmbHeldFromGround = false
			sentToss(s, "Floater", env.now)
			return { "TossFloater" }
		elseif isDown and not env.airborne and (env.ownTossLive or InputLogic.floaterPending(s, env)) then
			-- R-127 (A-042.2): a second press inside the floater toss's echo latch arms the hit, never a second toss;
			-- R-132: also after the echo, until the toss is drawn
			s.lmbHeldFromGround = false
			return { "TryServe" }
		end
		if isDown then
			s.lmbHeldFromGround = false
			if InputLogic.pressIsAir(s, env) then -- T-072 (b): before the stance check
				if env.airborne then
					startSpike(s, nil, env.now)
					return { "SpikeStart" }
				end
				startSpike(s, env.now, env.now) -- R-029: with the T-052 take-off grace
				return { "SpikeStartTakeoffPress" }
			elseif InputLogic.inStance(s, env) then
				startReceive(s, env.now)
				return { "ReceiveStart" }
			end
			s.lmbHeldFromGround, s.lmbConsumed = true, false -- T-052: charges at our take-off, if still held
			return {}
		end
		s.lmbHeldFromGround = false
		if s.spikeCharging then
			s.spikeCharging = false
			return { "SpikeRelease" }
		elseif InputLogic.inStance(s, env) and s.receiveCharging then
			s.receiveCharging = false
			-- T-255 part C (1d): released at 0 charge -> nothing (no touch, nothing armed)
			if not InputLogic.releaseActs(TouchMath.receiveCharge(env.now - s.receiveChargeStart)) then
				return { "ReceiveZero" }
			end
			return { "ReceiveRelease" }
		end
		s.receiveCharging = false
		return {}
	elseif setKey then
		local back = action == "SetBackward"
		if isDown then
			-- T-255 part C (1a, SPIKED: every charge press restarts its meter at 0): the other set key while charging
			-- restarts the set charge at 0 in the new direction, and from then on only that key's release sets (was: the
			-- first key decides, the other press ignored).
			s.setCharging, s.setChargeStart, s.setBack = true, env.now, back
			s.armedSet = nil -- a new charge replaces an armed release
			return { "SetStart" }
		elseif s.setCharging and s.setBack == back then
			s.setCharging = false
			-- T-255 part C (1d): released at 0 charge -> nothing (no set, nothing armed)
			if not InputLogic.releaseActs(TouchMath.setCharge(env.now - s.setChargeStart)) then
				return { "SetZero" }
			end
			return { "SetRelease" }
		end
	elseif action == "BumpStance" and isDown and s.spikeCharging then
		if not s.spikeFeint then
			s.spikeFeint = true
			return { "Feint" }
		end
	elseif action == "BumpStance" and isDown then
		s.blockHeld = true -- T-023: no spike charge running -> block intent
	elseif action == "BumpStance" and not isDown then
		s.receiveCharging = false -- stance dropped mid-charge
		s.blockHeld = false
		s.tossRmbHeld = false
	end
	return {}
end

-- R-115: a forced release (InputController made it: a menu / the Spectator role opened, the window lost focus, the
-- input lock, a rebind) is not the player letting go. Every touch charge is dropped without a touch: no spike / receive /
-- set request and nothing armed; the armed set goes too (ActionController drops its other armed buffers on "DropArmed").
function InputLogic.cancelCharges(s: State)
	s.spikeCharging = false
	s.spikeFeint = false
	s.spikeTakeoffAt = nil
	s.spikeBeenAirborne = true
	s.receiveCharging = false
	s.setCharging = false
	s.armedSet = nil
	s.carrySet = nil -- R-032
	s.lmbHeldFromGround = false
	s.lmbConsumed = false
	s.practiceCharging = false -- T-134
end

-- R-115: one InputController.Changed event. `tag` "forced" on a release -> cancelCharges (the held RMB's block / toss
-- intent is dropped with it, as a real RMB release would) and "DropArmed"; anything else -> onInput. Never a
-- "*Release" effect for a forced release.
function InputLogic.onEvent(s: State, action: string, isDown: boolean, tag: string?, env: Env): { string }
	if tag == "forced" and not isDown then
		InputLogic.cancelCharges(s)
		if action == "BumpStance" then
			s.blockHeld = false
			s.tossRmbHeld = false
		end
		return { "DropArmed" }
	end
	return InputLogic.onInput(s, action, isDown, env)
end

-- T-052: CharacterController released our charged jump at os.clock `at` (the take-off frame).
function InputLogic.onTakeoff(s: State, at: number, env: Env): { string }
	s.jumpReleasedAt, s.jumpBeenAirborne = at, false -- R-029
	local held = s.lmbHeldFromGround and env.primaryDown
	if env.diving or not TouchMath.spikeStartFromGround(held, s.lmbConsumed, true) then
		return {}
	end
	s.lmbHeldFromGround = false
	startSpike(s, at, at)
	return { "SpikeFromTakeoff" }
end

-- T-024: our dive started: every charge and held intent is dropped, except a set charge / armed set (T-096 part 2:
-- it carries into the dive's hit window as a diving set; `step` cancels it when the window closes).
function InputLogic.onDiveStart(s: State)
	s.receiveCharging = false
	s.spikeCharging = false
	s.blockHeld = false
	s.lmbHeldFromGround = false
	s.wasDiving = true
	s.carrySet = nil -- R-032
end

-- Every frame (ActionController.stepBuffers, before the armed buffers): landing bookkeeping, the landing cancel, the
-- dive-end resume and the held-LMB receive charge.
function InputLogic.step(s: State, env: Env): { string }
	local fx = {}
	if s.jumpReleasedAt then -- R-029: clear our released jump once it has landed
		if env.airborne then
			s.jumpBeenAirborne = true
		elseif s.jumpBeenAirborne then
			s.jumpReleasedAt = nil
		end
	end
	if s.wasDiving and not env.diving then -- T-072 (d)
		s.blockHeld = env.bumpDown and not s.tossRmbHeld and not s.spikeCharging
		s.lmbHeldFromGround, s.lmbConsumed = env.primaryDown, false
		table.insert(fx, "DiveResume")
		local carry = s.carrySet
		if carry then -- R-032: the set pressed in the last Dive.PressCarry of the recovery
			s.carrySet = nil
			s.setCharging, s.setChargeStart, s.setBack = true, env.now, carry.back
			s.armedSet = nil
			table.insert(fx, "SetStart")
			if carry.released then
				s.setCharging = false
				table.insert(fx, "SetRelease")
			end
		end
	end
	s.wasDiving = env.diving
	if env.diving and not env.diveSetOpen and (s.setCharging or s.armedSet) then -- T-096 part 2
		s.setCharging = false
		s.armedSet = nil
		table.insert(fx, "SetCancel")
	end
	if InputLogic.practiceChargeLost(s, env) then -- R-240 item 3
		s.practiceCharging = false
		table.insert(fx, "PracticeChargeCancel")
	end
	refreshLatch(s, env)
	local pend = s.pendingToss
	if pend and not InputLogic.holdsServe(s, env) then -- R-033 Fix 1: the ball was taken away
		s.pendingToss = nil
	elseif pend and not env.airborne then
		s.pendingToss = nil
		if env.now - pend.at <= env.tossLandBuffer + 1e-9 then
			if pend.kind == "Jump" then
				-- as onInput's ground RMB toss; only while RMB is still down (a released RMB already cleared it)
				s.tossRmbHeld = env.bumpDown
				sentToss(s, "Jump", env.now)
				table.insert(fx, "TossJump")
			else
				sentToss(s, "Floater", env.now)
				table.insert(fx, "TossFloater")
			end
		end
	end
	if s.spikeCharging and InputLogic.spikeFloorCancels(s, env) then
		s.spikeCharging = false
		table.insert(fx, "SpikeCancel")
		if env.primaryDown then -- T-072 (c)
			s.lmbHeldFromGround, s.lmbConsumed = true, false
		end
	end
	if s.receiveCharging and env.jumpCharging then
		-- T-255 part C (1c): the Space press ends the stance, so a running receive charge is dropped (no touch). A still
		-- held LMB counts as held from the ground (T-052): it charges the spike at our take-off, or the receive again in
		-- the stance after the landing (T-072 a).
		s.receiveCharging = false
		table.insert(fx, "ReceiveCancel")
		if env.primaryDown then
			s.lmbHeldFromGround, s.lmbConsumed = true, false
		end
	end
	if
		not env.diving
		and not s.receiveCharging
		and not s.spikeCharging
		and s.lmbHeldFromGround
		and env.primaryDown
		and not env.airborne
		and InputLogic.inStance(s, env)
	then -- T-072 (a)
		startReceive(s, env.now)
		table.insert(fx, "ReceiveStart")
	end
	return fx
end

-- T-255 part C (1e, SPIKED): no jump while we hold the serve ball or with the root `rootHeight` studs or more above the
-- floor top (Jump.MaxRootHeight; standing on something). A press then does nothing (jumpPress `blocked`: no pending, no
-- buffer), and a held Space never resumes there. nil height = unknown = not blocked by it.
function InputLogic.jumpBlocked(holdingBall: boolean, rootHeight: number?, maxRootHeight: number?): boolean
	local cap = maxRootHeight or Config.Jump.MaxRootHeight
	return holdingBall or (rootHeight ~= nil and rootHeight >= cap)
end

-- T-255 part C (1e, SPIKED: no sprint start in the air or while charging a jump): is the sprint on this frame? `want` =
-- Shift held and every other sprint condition (moving, stamina, not locked / recharging / in the stance). A sprint
-- already running (`wasSprinting`, the state last sent) carries on through a jump charge and the air; a new one starts
-- only on the floor with no jump charge running.
function InputLogic.sprintNow(
	want: boolean,
	wasSprinting: boolean,
	grounded: boolean,
	jumpCharging: boolean
): boolean
	return want and (wasSprinting or (grounded and not jumpCharging))
end

-- T-259 part C (human 6:0x PM Dec 8: "holding a and d in the air is always walking speed"): the share of the move
-- input that is sideways (A / D): |moveDir . right| over the move's horizontal length, `right` = the camera's right
-- (PlayerModule builds MoveDirection from the camera, so A / D lie along it). 0 for no move / a non-finite input.
function InputLogic.sideShare(moveDir: Vector3, right: Vector3): number
	local m = Vector3.new(moveDir.X, 0, moveDir.Z)
	local r = Vector3.new(right.X, 0, right.Z)
	local ml, rl = m.Magnitude, r.Magnitude
	if not (ml > 1e-6 and rl > 1e-6) or ml ~= ml or rl ~= rl then
		return 0
	end
	return math.clamp(math.abs(m:Dot(r)) / (ml * rl), 0, 1)
end

-- T-259 part C: the Humanoid's WalkSpeed (= the air control's target speed along MoveDirection) this frame. On the floor
-- it is `groundSpeed` (walk / sprint / stance / the charge slowdown, as before). In the air the sideways part of the
-- target is never above `walkSpeed`: speed = min(groundSpeed, walkSpeed / sideShare), so D alone steers at walk speed
-- whatever you did before the jump (was: a sprint jump glided at sprint speed), W alone keeps its speed (the forward
-- sprint jump is not capped; Q-209), and a diagonal keeps its direction with the sideways part at walk speed.
function InputLogic.airSteerSpeed(
	groundSpeed: number,
	walkSpeed: number,
	sideShareNow: number,
	airborne: boolean
): number
	if not airborne or sideShareNow <= 1e-6 then
		return groundSpeed
	end
	return math.min(groundSpeed, walkSpeed / sideShareNow)
end

-- T-255 part C (1e, SPIKED: no V start in the air or while charging a jump): is Recharge on this frame? On the floor only
-- (as before), and it can't start while our jump charge runs (the charge carries on; was: V cancelled the charge).
function InputLogic.rechargeNow(
	vDown: boolean,
	wasRecharging: boolean,
	grounded: boolean,
	jumpCharging: boolean
): boolean
	return vDown and grounded and (wasRecharging or not jumpCharging)
end

-- CharacterController (T-072 e): may a jump charge start now?
function InputLogic.jumpMayCharge(
	grounded: boolean,
	insideTakeoff: boolean,
	recharging: boolean,
	diving: boolean
): boolean
	return grounded and not insideTakeoff and not recharging and not diving
end

-- T-253 part B: what a Space press does. Inside the jump lockout (Jump.Lockout from a real jump's release) nothing:
-- no charge and no pending (no buffer). Else the charge starts now if it may (jumpMayCharge), else it is pending.
-- T-255 part C (1e): `blocked` (jumpBlocked: holding the ball / root too high) -> "ignore" the same way.
function InputLogic.jumpPress(
	mayCharge: boolean,
	lockedOut: boolean,
	blocked: boolean?
): "charge" | "pending" | "ignore"
	if lockedOut or blocked then
		return "ignore"
	end
	return if mayCharge then "charge" else "pending"
end

-- T-072 (e): Jump held from a press that couldn't charge yet (pending) -> start the charge this frame?
function InputLogic.jumpResumes(
	pending: boolean,
	jumpDown: boolean,
	charging: boolean,
	grounded: boolean,
	insideTakeoff: boolean,
	recharging: boolean,
	diving: boolean
): boolean
	return pending
		and jumpDown
		and not charging
		and InputLogic.jumpMayCharge(grounded, insideTakeoff, recharging, diving)
end

-- R-133: a Jump release. A forced one (R-115: menu / Spectator / focus loss / input lock / rebind, also when a freeze
-- held it back to the unfreeze) is not the player letting go: a running charge is dropped, nothing is sent ("cancel").
-- A real release (or a real one delivered at the unfreeze) launches the charge ("jump"). No charge -> "none".
-- CharacterController clears jumpPending on every release.
function InputLogic.jumpRelease(isForced: boolean, charging: boolean): "jump" | "cancel" | "none"
	if not charging then
		return "none"
	end
	return if isForced then "cancel" else "jump"
end

-- R-140: the bump stance CharacterController reports (T-049: Bump held, on the floor, the toss RMB not held). A dive
-- reports no stance (its path sends false), so a flush mid-dive doesn't flicker the flag.
-- T-255 part C (1c, SPIKED): `jumpHeld` = our jump charge runs or we are inside our own take-off frames: no stance from
-- the Space press until the landing (back on the landing frame if RMB is still held). nil = false.
function InputLogic.stanceNow(
	bumpDown: boolean,
	grounded: boolean,
	tossRmbHeld: boolean,
	diving: boolean,
	jumpHeld: boolean?
): boolean
	return bumpDown and grounded and not tossRmbHeld and not diving and not jumpHeld
end

-- R-140: does a flag the server reads at a TouchRequest's arrival (blocking, bump stance) differ from the last
-- ActionState sent? Then the ActionState goes first: both remotes are reliable and kept in order, so the server sets
-- the flag before it reads it.
function InputLogic.flagsStale(
	blockHeld: boolean,
	sentBlocking: boolean,
	stance: boolean,
	sentStance: boolean
): boolean
	return blockHeld ~= sentBlocking or stance ~= sentStance
end

-- R-217: the local humanoid died (reset, fall out of the world) and this death isn't handled yet: drop everything the
-- character runs (DropAll) and send the all-false ActionState once. `handled` is reset per character (onCharacter).
function InputLogic.deathDrop(health: number, handled: boolean): boolean
	return health <= 0 and not handled
end

-- R-217: the ActionState flags a dead body keeps on the server until it respawns (PlayerStateService's Died handler
-- and a message arriving from a dead character). Clears them in place; returns whether `blocking` was on (the
-- caller mirrors it to the NetBlocking attribute).
export type DeathFlags = {
	sprinting: boolean,
	recharging: boolean,
	bumpStance: boolean,
	blocking: boolean,
	pendingJumpCharge: number?,
}

function InputLogic.dropOnDeath(state: DeathFlags): boolean
	local wasBlocking = state.blocking
	state.sprinting, state.recharging, state.bumpStance, state.blocking = false, false, false, false
	state.pendingJumpCharge = nil
	return wasBlocking
end

-- T-024 / T-072 (f): Dive pressed: "now" (on the floor, not in our take-off), "queue" (air: dives on touchdown within
-- Dive.LandBuffer) or "none" (already diving). T-253 part C: `lockedOut` (DiveMath.lockedOut at the press) -> "none":
-- a press inside the dive lockout does nothing (not even a queued air press).
function InputLogic.diveDecision(
	grounded: boolean,
	insideTakeoff: boolean,
	diving: boolean,
	lockedOut: boolean?
): "now" | "queue" | "none"
	if diving or lockedOut then
		return "none"
	end
	if grounded and not insideTakeoff then
		return "now"
	end
	return "queue"
end

-- R-084: the queued air press (diveDecision "queue") on a Heartbeat. "fire" = the touchdown frame: one attempt, the
-- queue is cleared whether the dive starts or is refused (no retry every frame, no late ghost dive). "expire" = the
-- LandBuffer ran out, or nothing is queued (`queuedUntil` 0). "wait" = still in the air / in our take-off frames.
function InputLogic.queuedDiveStep(
	queuedUntil: number,
	now: number,
	grounded: boolean,
	insideTakeoff: boolean
): ("fire" | "wait" | "expire", number)
	if queuedUntil == 0 or now > queuedUntil then
		return "expire", 0
	end
	if grounded and not insideTakeoff then
		return "fire", 0
	end
	return "wait", queuedUntil
end

-- R-127: an armed floater hit (TryServe) when our toss isn't drawn this frame. `awaiting` = it was pressed inside the
-- echo latch, before the toss was drawn. "live" = the toss is drawn and the arm was already counting (the normal
-- buffer); "drawn" = the toss we waited for is drawn now: the Serve.BufferTime window starts here; "wait" = still
-- waiting for the toss (at most Serve.TossEchoTimeout after the press); "whiff" = it never came; "drop" = no toss to
-- hit (the old behaviour: the arm goes quietly).
function InputLogic.serveAwait(
	awaiting: boolean,
	tossDrawn: boolean,
	now: number,
	pressedAt: number,
	timeout: number?
): "live" | "drawn" | "wait" | "whiff" | "drop"
	if tossDrawn then
		return if awaiting then "drawn" else "live"
	elseif not awaiting then
		return "drop"
	elseif now - pressedAt < (timeout or Config.Serve.TossEchoTimeout) then
		return "wait"
	end
	return "whiff"
end

return InputLogic
