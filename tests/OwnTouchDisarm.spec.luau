--!strict
-- R-098 (classes D exit paths / L re-entrancy): an armed buffer of one kind survived our own touch of another kind. In
-- the bump stance, an early LMB release arms the Receive for 0.5 s (Receive.BufferTime); the ball reaches the set box
-- first and F sends our Set. The drawn ball is now our own set; when it crosses the receive slab the armed Receive fires
-- into it. Inside Net.OwnRetouchGuard (0.15 s) R-086 drops it; between 0.15 and 0.5 s it is sent and the server faults
-- DoubleTouch. Now InputLogic.disarmOnOwnTouch(kind) lists the buffers our own sent touch clears (every one for
-- Receive / Set / Spike / Feint / Dive, none for Block / Serve), and ActionController clears them right after the send.
--
-- Rows:
--   * the pure table: each kind -> which buffers it clears;
--   * a client mirror of ActionController's render step (armed Receive -> armed Spike -> armed Set, each an
--     InputLogic.bufferStep on the drawn ball's move this frame, then ownTouchDrop before the send) at 30 / 60 / 144 fps:
--     armed Receive, our Set fires at frame 0, our set's ball crosses the receive box at +0.2 / +0.3 / +0.45 s -> no
--     Receive request. The same for an armed Spike / armed Set and our own touch of another kind;
--   * controls: an armed Receive with no own touch still fires; our Block, then an armed Receive, still fires;
--   * the mutation: skip the disarm -> the +0.2 … +0.45 s Receive rows send a Receive (the DoubleTouch fault).
--
-- R-100 (class C prediction exits): if the server rejects the own touch that disarmed the buffers, the ball was never
-- touched, so ActionController puts back the cleared buffers that are still live and whose slot is empty
-- (InputLogic.restoreOnReject; keyed by the sent touch's clientTime; the touch's answer drops them). Rows:
--   * the pure table: live + empty slot -> restored; expired / exactly at expiry / slot taken / nothing saved -> not;
--   * the review's case at 30 / 60 / 144: Receive armed, our Set at frame 0, rejected at +0.1, the server path crosses
--     the receive box at +0.2 / +0.3 -> 1 Receive sent; the reject after the Receive's expiry -> nothing restored; a new
--     Receive press between the disarm and the reject -> the newer one is kept; an accepted Set (its answer arrives)
--     -> nothing restored and 0 Receive; a reject for another clientTime -> nothing restored;
--   * the mutation: skip the restore -> the review's case sends 0 Receives.

local Config = require("../src/shared/Config")
local InputLogic = require("../src/shared/InputLogic")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local ME = 101
local MATE = 102
local ROOT = CFrame.lookAt(Vector3.new(-6, 3, 0), Vector3.new(0, 3, 0))
local T1 = 50 -- the frame our first touch is sent

type Drawn = { traj: Trajectory.Trajectory, kind: string?, toucher: number? }
type Armed = { releasedAt: number, expires: number }

-- A ball that is at `target` at T1 + d, coming in at 60 studs/s in front of the root, launched at T1.
local function ballThrough(target: Vector3, d: number): Trajectory.Trajectory
	local v = -ROOT.LookVector * 60 -- fast, so the box entry is within ~0.04 s of `d`
	local p0 = target - v * d + Vector3.new(0, 0.5 * Config.Ball.Gravity * d * d, 0)
	return Trajectory.new(p0, v, T1)
end

local function receiveCentre(): Vector3
	local cf = TouchMath.receiveBox(ROOT, 1)
	return cf.Position
end

local function spikeCentre(): Vector3
	local centre = TouchMath.spikeHand(ROOT, 1)
	return centre
end

local function setCentre(): Vector3
	return TouchMath.setBox(ROOT, 1).Position
end

local FRACTION = {
	Receive = function(a: Vector3, b: Vector3): number?
		return TouchMath.receiveSweepFraction(a, b, ROOT, 1, 0)
	end,
	Spike = function(a: Vector3, b: Vector3): number?
		return TouchMath.spikeSweepFraction(a, b, ROOT, 1, 0)
	end,
	Set = function(a: Vector3, b: Vector3): number?
		return TouchMath.setSweepFraction(a, b, ROOT, 1, 0)
	end,
}

type Run = {
	drawn: Drawn,
	armed: { [string]: Armed? },
	sent: { string },
	dropped: { string },
	cleared: { string },
	disarm: boolean,
}

-- ActionController's fireX: ownTouchDrop, then the send, then (R-098) the disarm. The drawn ball becomes our own touch
-- (its exact flight doesn't matter to these rows; the scenario sets the next ball).
local function send(run: Run, kind: string, at: number)
	local d = run.drawn
	if TouchMath.ownRetouch(d.kind, d.toucher, ME, kind, at, d.traj.t0) then
		table.insert(run.dropped, kind)
		return
	end
	table.insert(run.sent, kind)
	if run.disarm then
		local flags = InputLogic.disarmOnOwnTouch(kind) :: any
		for _, k in { "Receive", "Set", "Spike" } do
			if flags[k] and run.armed[k] then
				run.armed[k] = nil
				table.insert(run.cleared, k)
			end
		end
	end
end

-- ActionController's render step order: armed Receive, then stepSpike, then the armed Set.
local function step(run: Run, t: number, dt: number)
	local a = Trajectory.positionAt(run.drawn.traj, math.max(t - dt, run.drawn.traj.t0))
	local b = Trajectory.positionAt(run.drawn.traj, t)
	for _, kind in { "Receive", "Spike", "Set" } do
		local arm = run.armed[kind]
		if arm then
			local verdict, enteredAt =
				InputLogic.bufferStep(arm.releasedAt, arm.expires, t, t - dt, FRACTION[kind](a, b))
			if verdict == "fire" then
				run.armed[kind] = nil
				send(run, kind, enteredAt :: number)
			elseif verdict == "expire" then
				run.armed[kind] = nil
			end
		end
	end
end

-- One scenario: `armKind` armed `armedFor` s before T1 with `buffer`; at frame 0 we send `firstKind` (its ball is
-- `after`, by us unless `byMate`), then frames run to T1 + 0.7.
local function scenario(
	fps: number,
	armKind: string,
	buffer: number,
	firstKind: string?,
	after: Trajectory.Trajectory,
	disarm: boolean,
	byMate: boolean?
): Run
	local dt = 1 / fps
	local released = T1 - 0.02
	local run: Run = {
		-- before frame 0: a teammate's pass (not our touch)
		drawn = {
			traj = Trajectory.new(Vector3.new(30, 20, 0), Vector3.zero, T1 - 1),
			kind = "Receive",
			toucher = MATE,
		},
		armed = { [armKind] = { releasedAt = released, expires = released + buffer } },
		sent = {},
		dropped = {},
		cleared = {},
		disarm = disarm,
	}
	if firstKind then
		send(run, firstKind, T1)
	end
	run.drawn = { traj = after, kind = firstKind or "Receive", toucher = if byMate then MATE else ME }
	for f = 1, math.ceil(0.7 * fps) do
		step(run, T1 + f * dt, dt)
	end
	return run
end

local function count(list: { string }, kind: string): number
	local n = 0
	for _, k in list do
		if k == kind then
			n += 1
		end
	end
	return n
end

-- R-100 mirror: ActionController's disarm keeps what it cleared under the sent touch's clientTime; TouchRejected for
-- that clientTime -> InputLogic.restoreOnReject; the touch's answer (BallTrajectory requestTime) drops the record.
type Saved = { clientTime: number, buffers: InputLogic.Buffers }
type RejectRun = {
	drawn: Drawn,
	armed: { [string]: Armed? },
	sent: { string },
	restored: { string },
	saved: Saved?,
	newer: Armed?,
	fired: Armed?, -- the buffer record that sent the Receive
}

type RejectOpts = {
	ballAt: number, -- the ball crosses the receive box at T1 + ballAt
	rejectAt: number?, -- TouchRejected arrives at T1 + rejectAt (nil = never)
	rejectClientTime: number?, -- the rejected request's clientTime (default: our Set's, T1)
	answerAt: number?, -- our Set's answer arrives at T1 + answerAt (accepted; nil = never)
	pressAt: number?, -- a new Receive press (armed) at T1 + pressAt
	restore: boolean, -- false = the mutation (no restore on a reject)
}

local function rejectScenario(fps: number, o: RejectOpts): RejectRun
	local dt = 1 / fps
	local buffer = Tune.get("Receive.BufferTime")
	local released = T1 - 0.1 -- expires T1 + 0.4
	local run: RejectRun = {
		drawn = {
			traj = Trajectory.new(Vector3.new(30, 20, 0), Vector3.zero, T1 - 1),
			kind = "Receive",
			toucher = MATE,
		},
		armed = { Receive = { releasedAt = released, expires = released + buffer } },
		sent = {},
		restored = {},
	}
	-- frame 0: our Set is sent (ownTouchDrop passes: the drawn ball is a teammate's) -> disarm, saving what it cleared
	table.insert(run.sent, "Set")
	local cleared: InputLogic.Buffers = {}
	local flags = InputLogic.disarmOnOwnTouch("Set") :: any
	for _, k in { "Receive", "Set", "Spike" } do
		if flags[k] and run.armed[k] then
			(cleared :: any)[k] = run.armed[k]
			run.armed[k] = nil
		end
	end
	run.saved = { clientTime = T1, buffers = cleared }
	-- our predicted set: drawn far from every box until its verdict
	run.drawn =
		{ traj = Trajectory.new(Vector3.new(-40, 30, 0), Vector3.zero, T1), kind = "Set", toucher = ME }
	local pressed, rejected, answered = false, false, false
	for f = 1, math.ceil(math.max(0.8, buffer + 0.2) * fps) do -- T-249: past the 0.85 s expiry too
		local t = T1 + f * dt
		if o.pressAt and not pressed and t >= T1 + o.pressAt then
			pressed = true
			local rec = { releasedAt = t, expires = t + buffer }
			run.armed.Receive = rec
			run.newer = rec
		end
		if o.answerAt and not answered and t >= T1 + o.answerAt then
			answered = true -- accepted: the drawn ball is our set, and the record is dropped
			run.saved = nil
			run.drawn = { traj = ballThrough(receiveCentre(), o.ballAt), kind = "Set", toucher = ME }
		end
		if o.rejectAt and not rejected and t >= T1 + o.rejectAt then
			rejected = true
			if not answered then -- the prediction is cancelled: the drawn ball is the server's (the teammate's pass)
				run.drawn =
					{ traj = ballThrough(receiveCentre(), o.ballAt), kind = "Receive", toucher = MATE }
			end
			local sv = run.saved
			if sv and sv.clientTime == (o.rejectClientTime or T1) then
				run.saved = nil
				if o.restore then
					local back = InputLogic.restoreOnReject(
						sv.buffers,
						{ Receive = run.armed.Receive, Set = run.armed.Set, Spike = run.armed.Spike },
						t
					)
					for _, k in { "Receive", "Set", "Spike" } do
						if (back :: any)[k] then
							run.armed[k] = (sv.buffers :: any)[k]
							table.insert(run.restored, k)
						end
					end
				end
			end
		end
		-- the armed Receive step (the only armed kind here), then ownTouchDrop before the send
		local arm = run.armed.Receive
		if arm then
			local a = Trajectory.positionAt(run.drawn.traj, math.max(t - dt, run.drawn.traj.t0))
			local b = Trajectory.positionAt(run.drawn.traj, t)
			local verdict, enteredAt =
				InputLogic.bufferStep(arm.releasedAt, arm.expires, t, t - dt, FRACTION.Receive(a, b))
			if verdict == "fire" then
				run.armed.Receive = nil
				local d = run.drawn
				if
					not TouchMath.ownRetouch(d.kind, d.toucher, ME, "Receive", enteredAt :: number, d.traj.t0)
				then
					table.insert(run.sent, "Receive")
					run.fired = arm
				end
			elseif verdict == "expire" then
				run.armed.Receive = nil
			end
		end
	end
	return run
end

return function(test)
	test(
		"disarmOnOwnTouch table: touches clear every armed buffer, Block / Serve / other clear none",
		function()
			for _, kind in { "Receive", "Set", "Spike", "Feint", "Dive" } do
				local d = InputLogic.disarmOnOwnTouch(kind)
				expect.truthy(d.Receive and d.Set and d.Spike, `{kind} clears all`)
			end
			for _, kind in { "Block", "Serve", "Toss", "JumpToss", "" } do
				local d = InputLogic.disarmOnOwnTouch(kind)
				expect.truthy(not d.Receive and not d.Set and not d.Spike, `{kind} clears none`)
			end
			expect.truthy(table.isfrozen(InputLogic.disarmOnOwnTouch("Set")), "frozen (shared)")
		end
	)

	test(
		"armed Receive, our Set at frame 0, our set crosses the receive box at +0.25 / +0.3 / +0.45 s",
		function()
			local buffer = Tune.get("Receive.BufferTime")
			expect.near(
				buffer,
				Config.Receive.BufferTime,
				1e-12,
				"Receive.BufferTime default (the review's 0.5 s; 0.85 since T-249)"
			)
			expect.truthy(buffer > 0.45, "the +0.45 s crossing is inside the buffer")
			-- T-244: the deeper box (Thickness 3.9) is entered ~0.06 s before its centre, so the first crossing is +0.25
			-- (was +0.2): its entry stays past Net.OwnRetouchGuard (0.15) and the mutant still sends a Receive.
			for _, fps in { 30, 60, 144 } do
				for _, d in { 0.25, 0.3, 0.45 } do
					local tag = `+{d} s @ {fps} fps`
					local traj = ballThrough(receiveCentre(), d)
					local run = scenario(fps, "Receive", buffer, "Set", traj, true)
					expect.equal(count(run.sent, "Set"), 1, `our Set sent ({tag})`)
					expect.equal(count(run.sent, "Receive"), 0, `no Receive request ({tag})`)
					expect.equal(count(run.dropped, "Receive"), 0, `nothing left to drop ({tag})`)
					expect.equal(
						count(run.cleared, "Receive"),
						1,
						`Receive buffer cleared by the Set ({tag})`
					)
					-- the mutation: skip the disarm -> the armed Receive fires into our own set after the guard
					local mut = scenario(fps, "Receive", buffer, "Set", traj, false)
					expect.equal(
						count(mut.sent, "Receive"),
						1,
						`mutation: a Receive is sent (DoubleTouch) ({tag})`
					)
				end
			end
		end
	)

	test(
		"armed Spike / armed Set, then our own touch of another kind: never fires into it (30 / 60 / 144)",
		function()
			-- Today's 0.1 s buffers sit inside the 0.15 s guard, so R-086 alone would drop these; the disarm clears them
			-- first. The 0.5 s rows show the rule holds if a buffer is ever tuned past the guard (mutation bites there).
			local cases = {
				{ arm = "Spike", first = "Set", centre = spikeCentre },
				{ arm = "Spike", first = "Receive", centre = spikeCentre },
				{ arm = "Set", first = "Receive", centre = setCentre },
				{ arm = "Set", first = "Spike", centre = setCentre },
				{ arm = "Receive", first = "Dive", centre = receiveCentre },
				{ arm = "Receive", first = "Feint", centre = receiveCentre },
			}
			for _, fps in { 30, 60, 144 } do
				for _, c in cases do
					for _, buffer in { Tune.get(`{c.arm}.BufferTime`), 0.5 } do
						for _, d in { 0.05, 0.2, 0.3, 0.45 } do
							if d <= buffer - 0.03 then
								local tag = `{c.arm} armed {buffer} s, own {c.first}, +{d} s @ {fps} fps`
								local traj = ballThrough(c.centre(), d)
								local run = scenario(fps, c.arm, buffer, c.first, traj, true)
								expect.equal(count(run.sent, c.arm), 0, `no {c.arm} request ({tag})`)
								expect.equal(count(run.cleared, c.arm), 1, `cleared ({tag})`)
								local mut = scenario(fps, c.arm, buffer, c.first, traj, false)
								local fired = count(mut.sent, c.arm) + count(mut.dropped, c.arm)
								expect.equal(fired, 1, `mutation: the buffer fires into our touch ({tag})`)
								if d >= Config.Net.OwnRetouchGuard + 0.1 then -- the spike sphere is entered up to ~0.06 s before `d`
									expect.equal(
										count(mut.sent, c.arm),
										1,
										`mutation: sent after the guard ({tag})`
									)
								end
							end
						end
					end
				end
			end
		end
	)

	test(
		"controls: an armed Receive with no own touch still fires; our Block, then an armed Receive, still fires",
		function()
			local buffer = Tune.get("Receive.BufferTime")
			for _, fps in { 30, 60, 144 } do
				for _, d in { 0.2, 0.3, 0.45 } do
					local tag = `+{d} s @ {fps} fps`
					local traj = ballThrough(receiveCentre(), d)
					-- a teammate's ball (no own touch at frame 0)
					local mate = scenario(fps, "Receive", buffer, nil, traj, true, true)
					expect.equal(count(mate.sent, "Receive"), 1, `teammate's ball: Receive fires ({tag})`)
					-- our Block at frame 0: clears nothing; the deflection is legal to receive (R-086 exempts a live Block)
					local block = scenario(fps, "Receive", buffer, "Block", traj, true)
					expect.equal(count(block.sent, "Block"), 1, `our Block sent ({tag})`)
					expect.equal(count(block.cleared, "Receive"), 0, `Block clears nothing ({tag})`)
					expect.equal(count(block.sent, "Receive"), 1, `after our Block: Receive fires ({tag})`)
				end
				-- a Serve hit clears nothing either (the toss buffer is never listed)
				local serve =
					scenario(fps, "Receive", buffer, "Serve", ballThrough(receiveCentre(), 0.3), true)
				expect.equal(count(serve.cleared, "Receive"), 0, `Serve clears nothing @ {fps} fps`)
			end
		end
	)

	test(
		"restoreOnReject table: live + empty slot -> back; expired / at expiry / taken / not saved -> not",
		function()
			local rec = { expires = 10 }
			local newer = { expires = 11 }
			local back = InputLogic.restoreOnReject({ Receive = rec, Set = rec, Spike = rec }, {}, 9.9)
			expect.truthy(
				back.Receive == rec and back.Set == rec and back.Spike == rec,
				"all three live, empty -> all back"
			)
			back = InputLogic.restoreOnReject({ Receive = rec }, {}, 10.1)
			expect.truthy(back.Receive == nil, "expired -> not restored")
			back = InputLogic.restoreOnReject({ Receive = rec }, {}, 10)
			expect.truthy(back.Receive == nil, "exactly at expires -> not restored (must be after now)")
			back = InputLogic.restoreOnReject({ Receive = rec }, { Receive = newer }, 9)
			expect.truthy(back.Receive == nil, "slot taken by a newer press -> kept, not overwritten")
			back = InputLogic.restoreOnReject({ Set = rec }, { Receive = newer }, 9)
			expect.truthy(back.Set == rec and back.Receive == nil, "per kind: Set back, Receive untouched")
			back = InputLogic.restoreOnReject({}, {}, 0)
			expect.truthy(next(back) == nil, "nothing saved -> nothing back")
		end
	)

	test(
		"R-100: Receive armed, our Set rejected at +0.1, ball at +0.2 / +0.3 -> 1 Receive (30 / 60 / 144)",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, d in { 0.2, 0.3 } do
					local tag = `+{d} s @ {fps} fps`
					local run = rejectScenario(fps, { ballAt = d, rejectAt = 0.1, restore = true })
					expect.equal(count(run.restored, "Receive"), 1, `Receive restored ({tag})`)
					expect.equal(count(run.sent, "Receive"), 1, `1 Receive sent after the reject ({tag})`)
					-- the mutation: no restore -> the ball drops
					local mut = rejectScenario(fps, { ballAt = d, rejectAt = 0.1, restore = false })
					expect.equal(count(mut.sent, "Receive"), 0, `mutation: 0 Receives ({tag})`)
				end
			end
		end
	)

	test("R-100: reject after the Receive's expiry -> nothing restored (30 / 60 / 144)", function()
		for _, fps in { 30, 60, 144 } do
			local buffer = Tune.get("Receive.BufferTime") -- T-249: the expiry from Config (0.85; was 0.5 with ball 0.55 / reject 0.45)
			local run =
				rejectScenario(fps, { ballAt = buffer + 0.05, rejectAt = buffer - 0.05, restore = true })
			expect.equal(#run.restored, 0, `nothing restored @ {fps} fps`)
			expect.equal(count(run.sent, "Receive"), 0, `0 Receive @ {fps} fps`)
		end
	end)

	test("R-100: a new Receive press between the disarm and the reject -> the newer one is kept", function()
		for _, fps in { 30, 60, 144 } do
			for _, d in { 0.3, 0.5 } do
				local tag = `+{d} s @ {fps} fps`
				-- the old buffer expires at +0.4, the newer press (+0.05) at ~+0.55: a +0.5 ball only the newer can play
				local run =
					rejectScenario(fps, { ballAt = d, rejectAt = 0.1, pressAt = 0.05, restore = true })
				expect.equal(#run.restored, 0, `nothing restored over the newer press ({tag})`)
				expect.equal(count(run.sent, "Receive"), 1, `1 Receive ({tag})`)
				expect.truthy(run.fired ~= nil and run.fired == run.newer, `the newer press fired ({tag})`)
			end
		end
	end)

	test(
		"R-100: accepted Set -> nothing restored, 0 Receive; a reject for another clientTime -> nothing",
		function()
			for _, fps in { 30, 60, 144 } do
				for _, d in { 0.2, 0.3 } do
					local tag = `+{d} s @ {fps} fps`
					-- accepted: the answer drops the record; a stray reject with the same clientTime afterwards restores nothing
					local ok =
						rejectScenario(fps, { ballAt = d, answerAt = 0.1, rejectAt = 0.15, restore = true })
					expect.equal(#ok.restored, 0, `accepted: nothing restored ({tag})`)
					expect.equal(count(ok.sent, "Receive"), 0, `accepted: 0 Receive into our own set ({tag})`)
					-- another request's reject (clientTime 0.5 s earlier): not ours to restore
					local other = rejectScenario(
						fps,
						{ ballAt = d, rejectAt = 0.1, rejectClientTime = T1 - 0.5, restore = true }
					)
					expect.equal(#other.restored, 0, `other clientTime: nothing restored ({tag})`)
					expect.equal(count(other.sent, "Receive"), 0, `other clientTime: 0 Receive ({tag})`)
				end
			end
		end
	)
end
