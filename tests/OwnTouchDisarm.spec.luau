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
		"armed Receive, our Set at frame 0, our set crosses the receive box at +0.2 / +0.3 / +0.45 s",
		function()
			local buffer = Tune.get("Receive.BufferTime")
			expect.near(buffer, 0.5, 1e-12, "Receive.BufferTime default (the review's 0.5 s)")
			for _, fps in { 30, 60, 144 } do
				for _, d in { 0.2, 0.3, 0.45 } do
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
end
