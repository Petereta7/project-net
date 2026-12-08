--!strict
-- T-072 input-window simulator (not a spec; used by tests/InputWindows.spec.luau and tools/input_windows.luau).
--
-- Drives the pure decisions (src/shared/InputLogic) the way the controllers call them, frame by frame at Sim.FPS (60 by default; T-079 also runs 30 and 144):
--   per frame: input events (in order) -> ActionController's render step (InputLogic.step) -> physics (floor state)
--   -> CharacterController's Heartbeat (jump charge / pending / queued dive).
-- CharacterController's jump / dive bookkeeping is mirrored here (it isn't a module of its own); every decision in it is
-- an InputLogic helper, so the mirror only wires them up like CharacterController.luau does.
--
-- World model: a released charged jump keeps FloorMaterial on the floor for FLOOR_LAG frames (R-029 measured 2–3),
-- then flies AIR_FRAMES frames; a dive is busy DIVE_FRAMES frames. Scenarios can also start airborne (landing at a
-- frame), hold the serve ball or have our own toss drawn over frame ranges.

local InputGate = require("../src/shared/InputGate")
local InputLogic = require("../src/shared/InputLogic")

local Sim = {}

Sim.FPS = 60
Sim.DT = 1 / 60
Sim.FLOOR_LAG = 2
Sim.AIR_FRAMES = 55
Sim.DIVE_FRAMES = 45
Sim.DIVE_WINDOW_FRAMES = 33 -- T-096 part 2: Dive.Duration 0.35 + HitWindowAfter 0.2 = 0.55 s
Sim.FREEZE_FRAMES = 120
Sim.GRACE = 0.15 -- Spike.TakeoffGrace
Sim.LAND_BUFFER = 0.1 -- Dive.LandBuffer
Sim.TOSS_LAND_BUFFER = 0.12 -- Serve.TossLandBuffer (R-033)
Sim.SERVE_BUFFER = 0.1 -- Serve.BufferTime (T-048)
Sim.TOSS_ECHO_TIMEOUT = 0.5 -- Serve.TossEchoTimeout (R-127)
Sim.PRESS_CARRY = 0.1 -- Dive.PressCarry (R-032)

-- T-079 class F: the frame rate. Every world duration is fixed in seconds (written as 60 fps frames) and rounded to
-- whole frames at `fps`; Sim.frames60(n) does the same for a scenario's durations. Offsets around a transition are
-- not scaled (−3 … +3 frames at each rate).
function Sim.frames60(n: number): number
	return math.round(n * Sim.FPS / 60)
end

function Sim.setFps(fps: number)
	Sim.FPS = fps
	Sim.DT = 1 / fps
	Sim.FLOOR_LAG = math.max(1, Sim.frames60(2)) -- R-029 measured 2–3 frames at 60
	Sim.AIR_FRAMES = Sim.frames60(55)
	Sim.DIVE_FRAMES = Sim.frames60(45)
	Sim.DIVE_WINDOW_FRAMES = Sim.frames60(33)
	Sim.FREEZE_FRAMES = Sim.frames60(120) -- T-067 Stillpoint.FreezeTime 2 s
end

Sim.setFps(60)

export type Range = { from: number, to: number } -- frames, `to` exclusive
-- T-107: `source` "real" (default; the human) or "inject" (the harness); `gameProcessed` as UserInputService gives it.
export type Input = {
	frame: number,
	action: string,
	down: boolean,
	source: InputGate.Source?,
	gameProcessed: boolean?,
	-- R-135: a mouse button / touch (a GUI can take it), the player typing (ChatFocus.typing) and the Roblox Esc menu
	-- open (GuiService.MenuIsOpen) at this event. All default false.
	pointer: boolean?,
	typing: boolean?,
	coreMenuOpen: boolean?,
}
export type Gate = (
	locked: boolean,
	source: InputGate.Source,
	isPress: boolean,
	gameProcessed: boolean,
	textBoxFocused: boolean,
	pointer: boolean?,
	coreMenuOpen: boolean?
) -> boolean
-- T-067 freeze edges: the world (jump, dive, landing, `airborneUntil`, holdingServe / ownToss) runs on world frames,
-- which stop while frozen; inputs and the log stay on real frames. While frozen (InputController + the controllers'
-- GameClock.isFrozen returns): a press is dropped (logged "PressDropped"), a release is held back and delivered at
-- the unfreeze, ActionController's step and CharacterController's Heartbeat don't run. At the unfreeze (GameClock.Changed
-- false, ActionController before InputController: alphabetical Start order) the hitter's InputLogic is reset
-- ("HitterReset"), then the held-back releases are delivered.
-- Technique1 press (not frozen) -> "TechniqueRequest"; if the server would accept (`techniqueAccept`, default: airborne
-- and our spike not sent yet, else own_touch / not_airborne) we are the hitter of a freeze from the next frame for
-- Sim.FREEZE_FRAMES ("Freeze"); with `predictFreeze` (R-038) from the press frame itself.
export type Scenario = {
	frames: number,
	airborneUntil: number?, -- starts in the air, lands on this world frame
	holdingServe: Range?,
	ownToss: Range?,
	freeze: Range?, -- another player's freeze over these real frames (we are not the hitter)
	-- R-038 slice 2: our accepted Technique1 is predicted (FreezeController:Predict): the freeze starts on the press
	-- frame itself, right after the press is handled (GameClock.predictFreeze fires Changed(true) inside the handler),
	-- so the rest of that frame is frozen too. Default: the server's freeze from the next frame.
	predictFreeze: boolean?,
	techniqueAccept: ((airborne: boolean, spiked: boolean) -> boolean)?,
	-- R-127: world frames where our drawn toss is at the punching hand (ActionController's serveFireFraction). The
	-- armed floater hit (TryServe) is mirrored from ActionController.tryServe / stepServe: the drawn toss counts as in
	-- the sphere from its first frame; an arm fires ("ServeFire") on a serveAt frame, else "ServeWhiff" / "ServeDrop".
	serveAt: Range?,
	-- R-084: is the dive affordable (predicted stamina >= cost) on this real frame? Default: always. A refused dive
	-- (not affordable, or Recharge held) logs CC "DiveRefused".
	diveAffordable: ((frame: number) -> boolean)?,
	-- T-107: the test input lock is on over these real frames. At its first frame InputController releases every
	-- action real input holds (logged IC "LockRelease"); a real event the gate drops is logged IC "RealDropped".
	inputLock: Range?,
	gate: Gate?, -- default InputGate.passes (a mutation row swaps it)
	inputs: { Input },
}
export type Entry = { frame: number, src: string, e: string }
export type Result = {
	log: { Entry },
	jumps: { number }, -- release frames that launched
	dives: { number }, -- dive start frames
	state: InputLogic.State,
	blockHeldAt: { [number]: boolean },
	spikeChargingAt: { [number]: boolean },
	receiveChargingAt: { [number]: boolean },
	airborneAt: { [number]: boolean }, -- per real frame
	frozenAt: { [number]: boolean }, -- per real frame
}

local function inRange(r: Range?, f: number): boolean
	return r ~= nil and f >= r.from and f < r.to
end

function Sim.run(scn: Scenario): Result
	local st = InputLogic.new()
	local log: { Entry } = {}
	local down: { [string]: boolean } = {}
	local downSrc: { [string]: InputGate.Source } = {} -- T-107: who pressed the held action
	local gate: Gate = scn.gate or InputGate.passes
	local jumps: { number } = {}
	local dives: { number } = {}
	local blockHeldAt, spikeAt, receiveAt, airAt, frozenAt = {}, {}, {}, {}, {}

	-- world (world frames)
	local wf = 0
	local jumpFrame: number? = nil
	local diveStart: number? = nil

	-- T-067 freeze
	local freezeR: Range? = scn.freeze
	local hitter = false
	local spiked = false
	local deferred: { string } = {}
	local accept = scn.techniqueAccept
		or function(airborne: boolean, wasSpiked: boolean): boolean
			return airborne and not wasSpiked
		end

	-- CharacterController mirror
	local charging = false
	local pending = false
	local releasedAt: number? = nil
	local beenAir = false
	local diveQueuedUntil = 0
	local sentRecharging = false

	-- ActionController armed serve mirror (R-127)
	type Armed = { expires: number, pressedAt: number, entered: boolean, awaiting: boolean }
	local armed: Armed? = nil

	local inputs = table.clone(scn.inputs)
	for i, inp in inputs do
		(inp :: any)._i = i
	end
	table.sort(inputs, function(a, b)
		if a.frame ~= b.frame then
			return a.frame < b.frame
		end
		return (a :: any)._i < (b :: any)._i
	end)
	local nextInput = 1

	local function note(f: number, src: string, fx: { string })
		for _, e in fx do
			table.insert(log, { frame = f, src = src, e = e })
			if e == "SpikeRelease" or e == "Feint" then
				spiked = true
			end
		end
	end

	local function airborneAt(w: number): boolean
		if scn.airborneUntil and w < scn.airborneUntil then
			return true
		end
		local j = jumpFrame
		return j ~= nil and w >= j + Sim.FLOOR_LAG and w < j + Sim.FLOOR_LAG + Sim.AIR_FRAMES
	end

	local function divingAt(w: number): boolean
		return diveStart ~= nil and w < (diveStart :: number) + Sim.DIVE_FRAMES
	end

	-- T-096 part 2: the dive's hit window (Dive.Duration + HitWindowAfter) is open; the sim's dive touch is never used.
	local function diveSetOpenAt(w: number): boolean
		return diveStart ~= nil and w >= diveStart and w <= (diveStart :: number) + Sim.DIVE_WINDOW_FRAMES
	end

	for f = 0, scn.frames - 1 do
		local t = wf * Sim.DT
		local function env(): InputLogic.Env
			return {
				now = t,
				airborne = airborneAt(wf),
				holdingServe = inRange(scn.holdingServe, wf),
				ownTossLive = inRange(scn.ownToss, wf),
				diving = divingAt(wf),
				primaryDown = down.PrimaryHit == true,
				bumpDown = down.BumpStance == true,
				grace = Sim.GRACE,
				tossLandBuffer = Sim.TOSS_LAND_BUFFER,
				tossEchoTimeout = Sim.TOSS_ECHO_TIMEOUT, -- R-127
				diveSetOpen = diveSetOpenAt(wf), -- T-096 part 2
				diveRemaining = if divingAt(wf)
					then ((diveStart :: number) + Sim.DIVE_FRAMES - wf) * Sim.DT
					else 0, -- R-032
				pressCarry = Sim.PRESS_CARRY, -- R-032
				jumpCharging = charging, -- T-255 part C (1c)
			}
		end
		-- ActionController.tryServe
		local function tryServe()
			if not inRange(scn.ownToss, wf) then
				armed = { expires = t + Sim.SERVE_BUFFER, pressedAt = t, entered = false, awaiting = true }
				note(f, "AC", { "ServeArmed" })
			elseif inRange(scn.serveAt, wf) then
				armed = nil
				note(f, "AC", { "ServeFire" })
			else
				armed = { expires = t + Sim.SERVE_BUFFER, pressedAt = t, entered = true, awaiting = false }
				note(f, "AC", { "ServeArmed" })
			end
		end
		-- ActionController.stepServe
		local function stepServe()
			local a = armed
			if not a then
				return
			end
			local live = inRange(scn.ownToss, wf)
			local w = InputLogic.serveAwait(a.awaiting, live, t, a.pressedAt, Sim.TOSS_ECHO_TIMEOUT)
			if w == "wait" then
				return
			elseif w == "whiff" then
				armed = nil
				note(f, "AC", { "ServeWhiff" })
				return
			elseif w == "drop" then
				armed = nil
				note(f, "AC", { "ServeDrop" })
				return
			elseif w == "drawn" then
				a.awaiting = false
				a.expires = math.max(a.pressedAt, t - Sim.DT) + Sim.SERVE_BUFFER
			end
			if not a.entered then
				if t <= a.expires + 1e-9 then
					a.entered = true
				else
					armed = nil
					note(f, "AC", { "ServeWhiff" })
					return
				end
			end
			if inRange(scn.serveAt, wf) then
				armed = nil
				note(f, "AC", { "ServeFire" })
			end
		end
		local function inside(): boolean
			return InputLogic.insideOwnTakeoff(releasedAt, beenAir, airborneAt(wf), t, Sim.GRACE)
		end
		local function startDive()
			diveQueuedUntil = 0
			charging = false
			pending = down.Jump == true
			diveStart = wf
			InputLogic.onDiveStart(st)
			table.insert(dives, f)
			note(f, "CC", { "Dive" })
		end
		-- CharacterController.tryDive: refused while Recharge is held or the dive isn't affordable.
		local function tryDive(): boolean
			local afford = scn.diveAffordable
			if down.Recharge or (afford and not afford(f)) then
				note(f, "CC", { "DiveRefused" })
				return false
			end
			startDive()
			return true
		end
		local function releaseJump()
			if not charging then
				return
			end
			charging = false
			if airborneAt(wf) or sentRecharging then -- T-255 part C (1e): only a Recharge in effect blocks it
				return
			end
			jumpFrame = wf
			releasedAt, beenAir = t, false
			table.insert(jumps, f)
			note(f, "CC", { "Jump" })
			note(f, "AC", InputLogic.onTakeoff(st, t, env()))
		end
		-- InputController.Changed -> ActionController's then CharacterController's handler
		local function deliver(action: string, isDown: boolean)
			if action == "Technique1" then
				if isDown then
					note(f, "AC", { "TechniqueRequest" })
					if accept(airborneAt(wf), spiked) and not inRange(freezeR, f + 1) then
						local from = if scn.predictFreeze then f else f + 1
						freezeR = { from = from, to = from + Sim.FREEZE_FRAMES }
						hitter = true
						note(f, "S", { "Freeze" })
					end
				end
				return
			end
			local fx = InputLogic.onInput(st, action, isDown, env())
			note(f, "AC", fx)
			if table.find(fx, "TryServe") then
				tryServe()
			end
			if action == "Jump" then
				if isDown then
					-- T-255 part C (1e): holding the serve ball -> the press does nothing (CharacterController jumpBlocked)
					local press = InputLogic.jumpPress(
						InputLogic.jumpMayCharge(
							not airborneAt(wf),
							inside(),
							down.Recharge == true,
							divingAt(wf)
						),
						false,
						InputLogic.jumpBlocked(InputLogic.holdsServe(st, env()), nil)
					)
					if press == "charge" then
						charging = true
						note(f, "CC", { "JumpCharge" })
					elseif press == "pending" then
						pending = true
					else
						pending = false
						note(f, "CC", { "JumpIgnored" })
					end
				else
					pending = false
					releaseJump()
				end
			elseif action == "Dive" and isDown then
				local d = InputLogic.diveDecision(not airborneAt(wf), inside(), divingAt(wf))
				if d == "now" then
					tryDive()
				elseif d == "queue" then
					diveQueuedUntil = t + Sim.LAND_BUFFER
				end
			end
		end

		local frozen = inRange(freezeR, f)
		-- 0. the unfreeze edge (GameClock.Changed false)
		local fr = freezeR
		if fr and f == fr.to then
			if hitter then
				hitter = false
				InputLogic.reset(st)
				note(f, "AC", { "HitterReset" })
			end
			local held = deferred
			deferred = {}
			for _, action in held do
				if not down[action] then
					deliver(action, false)
				end
			end
		end

		-- 0b. T-107: the lock goes on -> release what real input holds (InputController.SetInputLock -> releaseAll(true))
		local lockR = scn.inputLock
		if lockR and f == lockR.from then
			for action, isDown in down do
				if isDown and downSrc[action] == "real" then
					note(f, "IC", { "LockRelease" })
					down[action] = false
					if frozen then
						if not table.find(deferred, action) then
							table.insert(deferred, action)
						end
					else
						deliver(action, false)
					end
				end
			end
		end
		local locked = inRange(lockR, f)

		-- 1. input events
		while inputs[nextInput] and inputs[nextInput].frame == f do
			local inp = inputs[nextInput]
			nextInput += 1
			local src: InputGate.Source = inp.source or "real"
			-- R-135: InputController gates a press twice (lock / typing, then the key capture, then pointer / Esc menu);
			-- with no capture in the sim that is one call with every argument. A release gets typing false (InputEnded).
			if
				not gate(
					locked,
					src,
					inp.down,
					inp.gameProcessed == true,
					inp.down and inp.typing == true,
					inp.pointer == true,
					inp.down and inp.coreMenuOpen == true
				)
			then
				note(f, "IC", { "RealDropped" }) -- T-107
				continue
			end
			if inp.down then
				downSrc[inp.action] = src
			end
			if (down[inp.action] == true) ~= inp.down then
				if frozen and inp.down then
					note(f, "IC", { "PressDropped" }) -- T-067: by design
				elseif frozen then
					down[inp.action] = false
					if not table.find(deferred, inp.action) then
						table.insert(deferred, inp.action)
					end
				else
					down[inp.action] = inp.down
					deliver(inp.action, inp.down)
					frozen = inRange(freezeR, f) -- R-038: a predicted freeze holds from the press on
				end
			end
		end

		if not frozen then
			-- 2. ActionController render step
			note(f, "AC", InputLogic.step(st, env()))
			stepServe()

			-- 3. CharacterController Heartbeat
			local busy = false
			if diveStart then
				if divingAt(wf) then
					charging = false
					busy = true
				else
					diveStart = nil
				end
			end
			if not busy then
				local grounded = not airborneAt(wf)
				if releasedAt then
					if not grounded then
						beenAir = true
					elseif beenAir then
						releasedAt = nil
					end
				end
				-- R-084: one attempt on the touchdown frame; a refusal falls through to the normal frame
				local queued, queuedUntil = InputLogic.queuedDiveStep(diveQueuedUntil, t, grounded, inside())
				diveQueuedUntil = queuedUntil
				if not (queued == "fire" and tryDive()) then
					-- T-255 part C (1e): Recharge can't start while the jump charge runs
					local recharging = InputLogic.rechargeNow(
						down.Recharge == true,
						sentRecharging,
						grounded and not inside(),
						charging
					)
					if recharging ~= sentRecharging then
						sentRecharging = recharging
						note(f, "CC", { if recharging then "SendRecharging" else "SendNotRecharging" })
					end
					if recharging then
						if charging then
							pending = down.Jump == true
						end
						charging = false
					end
					if charging and not grounded then
						charging = false
						pending = true
					end
					if
						InputLogic.jumpResumes(
							pending,
							down.Jump == true,
							charging,
							grounded,
							inside(),
							recharging,
							false
						) and not InputLogic.jumpBlocked(InputLogic.holdsServe(st, env()), nil)
					then
						pending = false
						charging = true
						note(f, "CC", { "JumpCharge" })
					end
				end
			end
		end
		blockHeldAt[f] = st.blockHeld
		spikeAt[f] = st.spikeCharging
		receiveAt[f] = st.receiveCharging
		airAt[f] = airborneAt(wf)
		frozenAt[f] = frozen
		if not frozen then
			wf += 1
		end
	end

	return {
		log = log,
		jumps = jumps,
		dives = dives,
		state = st,
		blockHeldAt = blockHeldAt,
		spikeChargingAt = spikeAt,
		receiveChargingAt = receiveAt,
		airborneAt = airAt,
		frozenAt = frozenAt,
	}
end

-- Frames of every logged effect `e` (any source).
function Sim.frames(r: Result, e: string): { number }
	local out = {}
	for _, entry in r.log do
		if entry.e == e then
			table.insert(out, entry.frame)
		end
	end
	return out
end

-- Frames of any of the effects in `es`.
function Sim.framesAny(r: Result, es: { string }): { number }
	local out = {}
	for _, entry in r.log do
		if table.find(es, entry.e) then
			table.insert(out, entry.frame)
		end
	end
	return out
end

return Sim
