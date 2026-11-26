--!strict
-- T-072 input-window simulator (not a spec; used by tests/InputWindows.spec.luau and tools/input_windows.luau).
--
-- Drives the pure decisions (src/shared/InputLogic) the way the controllers call them, frame by frame at 60 fps:
--   per frame: input events (in order) -> ActionController's render step (InputLogic.step) -> physics (floor state)
--   -> CharacterController's Heartbeat (jump charge / pending / queued dive).
-- CharacterController's jump / dive bookkeeping is mirrored here (it isn't a module of its own); every decision in it is
-- an InputLogic helper, so the mirror only wires them up like CharacterController.luau does.
--
-- World model: a released charged jump keeps FloorMaterial on the floor for FLOOR_LAG frames (R-029 measured 2–3),
-- then flies AIR_FRAMES frames; a dive is busy DIVE_FRAMES frames. Scenarios can also start airborne (landing at a
-- frame), hold the serve ball or have our own toss drawn over frame ranges.

local InputLogic = require("../src/shared/InputLogic")

local Sim = {}

Sim.DT = 1 / 60
Sim.FLOOR_LAG = 2
Sim.AIR_FRAMES = 55
Sim.DIVE_FRAMES = 45
Sim.GRACE = 0.15 -- Spike.TakeoffGrace
Sim.LAND_BUFFER = 0.1 -- Dive.LandBuffer

export type Range = { from: number, to: number } -- frames, `to` exclusive
export type Input = { frame: number, action: string, down: boolean }
export type Scenario = {
	frames: number,
	airborneUntil: number?, -- starts in the air, lands on this frame
	holdingServe: Range?,
	ownToss: Range?,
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
}

local function inRange(r: Range?, f: number): boolean
	return r ~= nil and f >= r.from and f < r.to
end

function Sim.run(scn: Scenario): Result
	local st = InputLogic.new()
	local log: { Entry } = {}
	local down: { [string]: boolean } = {}
	local jumps: { number } = {}
	local dives: { number } = {}
	local blockHeldAt, spikeAt, receiveAt = {}, {}, {}

	-- world
	local jumpFrame: number? = nil
	local diveStart: number? = nil

	-- CharacterController mirror
	local charging = false
	local pending = false
	local releasedAt: number? = nil
	local beenAir = false
	local diveQueuedUntil = -1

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
		end
	end

	local function airborneAt(f: number): boolean
		if scn.airborneUntil and f < scn.airborneUntil then
			return true
		end
		local j = jumpFrame
		return j ~= nil and f >= j + Sim.FLOOR_LAG and f < j + Sim.FLOOR_LAG + Sim.AIR_FRAMES
	end

	local function divingAt(f: number): boolean
		return diveStart ~= nil and f < (diveStart :: number) + Sim.DIVE_FRAMES
	end

	for f = 0, scn.frames - 1 do
		local t = f * Sim.DT
		local function env(): InputLogic.Env
			return {
				now = t,
				airborne = airborneAt(f),
				holdingServe = inRange(scn.holdingServe, f),
				ownTossLive = inRange(scn.ownToss, f),
				diving = divingAt(f),
				primaryDown = down.PrimaryHit == true,
				bumpDown = down.BumpStance == true,
				grace = Sim.GRACE,
			}
		end
		local function inside(): boolean
			return InputLogic.insideOwnTakeoff(releasedAt, beenAir, airborneAt(f), t, Sim.GRACE)
		end
		local function startDive()
			diveQueuedUntil = -1
			charging = false
			pending = down.Jump == true
			diveStart = f
			InputLogic.onDiveStart(st)
			table.insert(dives, f)
			note(f, "CC", { "Dive" })
		end
		local function releaseJump()
			if not charging then
				return
			end
			charging = false
			if airborneAt(f) or down.Recharge then
				return
			end
			jumpFrame = f
			releasedAt, beenAir = t, false
			table.insert(jumps, f)
			note(f, "CC", { "Jump" })
			note(f, "AC", InputLogic.onTakeoff(st, t, env()))
		end

		-- 1. input events
		while inputs[nextInput] and inputs[nextInput].frame == f do
			local inp = inputs[nextInput]
			nextInput += 1
			if (down[inp.action] == true) ~= inp.down then
				down[inp.action] = inp.down
				-- ActionController's handler
				note(f, "AC", InputLogic.onInput(st, inp.action, inp.down, env()))
				-- CharacterController's handler
				if inp.action == "Jump" then
					if inp.down then
						if
							InputLogic.jumpMayCharge(
								not airborneAt(f),
								inside(),
								down.Recharge == true,
								divingAt(f)
							)
						then
							charging = true
							note(f, "CC", { "JumpCharge" })
						else
							pending = true
						end
					else
						pending = false
						releaseJump()
					end
				elseif inp.action == "Dive" and inp.down then
					local d = InputLogic.diveDecision(not airborneAt(f), inside(), divingAt(f))
					if d == "now" then
						startDive()
					elseif d == "queue" then
						diveQueuedUntil = t + Sim.LAND_BUFFER
					end
				end
			end
		end

		-- 2. ActionController render step
		note(f, "AC", InputLogic.step(st, env()))

		-- 3. CharacterController Heartbeat
		local busy = false
		if diveStart then
			if divingAt(f) then
				charging = false
				busy = true
			else
				diveStart = nil
			end
		end
		if not busy then
			local grounded = not airborneAt(f)
			if releasedAt then
				if not grounded then
					beenAir = true
				elseif beenAir then
					releasedAt = nil
				end
			end
			if grounded and not inside() and t <= diveQueuedUntil then
				startDive()
			else
				local recharging = down.Recharge == true and grounded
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
					)
				then
					pending = false
					charging = true
					note(f, "CC", { "JumpCharge" })
				end
			end
		end
		blockHeldAt[f] = st.blockHeld
		spikeAt[f] = st.spikeCharging
		receiveAt[f] = st.receiveCharging
	end

	return {
		log = log,
		jumps = jumps,
		dives = dives,
		state = st,
		blockHeldAt = blockHeldAt,
		spikeChargingAt = spikeAt,
		receiveChargingAt = receiveAt,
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
