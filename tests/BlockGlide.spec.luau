--!strict
-- T-104 part 2 (GDD 3.7): the bot block glide + lean, a situational choice.
--   * JumpMath.steer: part 0's air control toward a target (v <- v + clamp(target - v, accel x dt)): a release is
--     JumpMath.carry; the speed never passes the larger of the take-off speed and the target; linear at accel;
--   * BotDriver.steerAir: the target is along the net only (the root's X never changes, so never past NET_MARGIN), at
--     most Movement.WalkSpeed; the lean is on at the press, the move one input frame later; held side = no-op;
--   * BotDriver.airLeanSince / airLean: 0 before the press, on the ground, after the landing and on a non-block arc;
--   * BotDriver.glideSide: square while the square box covers the read crossing by Bot.GlideKeep; else the side
--     toward the crossing (lean included) when it beats square by Bot.GlideGain;
--   * the drift row: a hitter drifting 3 studs along the net after the blocker's take-off, read every GlideReadEvery
--     a reaction + VirtualLatency late: the gliding block's box holds the real crossing, a block locked at take-off
--     misses it; mutation (no air steering) fails it;
--   * BotDriver.blockReaim (Bot.BlockGlide 1, ground re-reads off): an airborne blocker's side changes only after
--     the read's delay; a mate whose box already covers the crossing keeps the other square; Bot.BlockGlide 0 = no
--     read, no steer (the default play, bit for bit).

local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local MatchRecord = require("./MatchRecord")
local MatchSim = require("./MatchSim")
local StillpointMath = require("../src/shared/StillpointMath")
local TouchMath = require("../src/shared/TouchMath")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

type Body = BotDriver.Body
type Air = BotDriver.Air

local STAND = BotBrain.STANDING_Y
local R = Config.Ball.Diameter / 2

local function withTunes(over: { [string]: number }, fn: () -> ())
	local saved: { [string]: number } = {}
	for path, v in over do
		saved[path] = Tune.get(path)
		Tune.set(path, v)
	end
	local ok, err = pcall(fn)
	for path, v in saved do
		Tune.set(path, v)
	end
	if not ok then
		error(err, 0)
	end
end

-- A standing full block jump from (side x 1.5, z) at game time t0.
local function blockAir(side: number, z: number, t0: number, charge: number?): Air
	local vy0 = BotBrain.launchVy(charge or 1, false)
	return {
		t0 = t0,
		start = Vector3.new(side * 1.5, STAND, z),
		hvel = Vector3.zero,
		vy0 = vy0,
		landAt = BotBrain.airTime(vy0),
		block = true,
		spike = false,
	}
end

-- The box-top crossing a full block meets at its apex: on the net plane, at the box centre's height.
local function apexCross(air: Air, z: number): (Vector3, number)
	local ta = BotBrain.apexTime(air.vy0)
	local root = BotDriver.airRoot(air, ta)
	return Vector3.new(0, root.Y + Config.Block.BoxUp, z), air.t0 + ta
end

local function body(side: number, air: Air?): Body
	local pos = Vector3.new(side * 1.5, STAND, 0)
	return {
		pos = pos,
		prevPos = pos,
		vel = Vector3.zero,
		facing = BotBrain.netFacing(side),
		side = side,
		air = air,
		lastAir = air,
		chargeFrom = nil,
		spikeFrom = nil,
		blockHeld = air ~= nil,
		stance = false,
		dive = nil,
		press = nil,
		task = nil,
		passive = false,
	}
end

-- The drift row's loop: the blocker re-reads the crossing every GlideReadEvery (difficulty 1), each read reaching it
-- reaimDelay(1) later and steering by glideSide; the hitter's crossing drifts linearly by `drift` studs along the net
-- from the take-off to the crossing. Returns the box margin on the real crossing at its time, the largest |X| change
-- of the root and the largest flat speed over the flight. `steer` false = locked at take-off (no air steering).
local function driftRun(side: number, drift: number, steer: boolean): (number, number, number)
	local air = blockAir(side, 0, 0)
	local cross0, crossAt = apexCross(air, 0)
	local function realZ(t: number): number
		return drift * math.clamp(t / crossAt, 0, 1)
	end
	local facing = BotBrain.netFacing(side)
	local every = Tune.get("Bot.GlideReadEvery")
	local delay = BotBrain.reaimDelay(1)
	local queue: { { at: number, z: number } } = {}
	local nextRead = 0
	local maxDx, maxV = 0, 0
	local g = 0
	while g < crossAt - 1e-9 do
		if g >= nextRead - 1e-12 then
			nextRead = g + every
			table.insert(queue, { at = g + delay, z = realZ(g) })
		end
		local read: { at: number, z: number }? = nil
		while #queue > 0 and queue[1].at <= g + 1e-12 do
			read = table.remove(queue, 1)
		end
		if read and steer then
			local c = Vector3.new(0, cross0.Y, read.z)
			local s = BotDriver.glideSide(air, facing, g, c, crossAt, 1)
			if s then
				BotDriver.steerAir(air, g, s, facing)
			end
		end
		local root = BotDriver.airRoot(air, g - air.t0)
		local _, hv = BotDriver.airCarry(air, g - air.t0)
		maxDx = math.max(maxDx, math.abs(root.X - air.start.X))
		maxV = math.max(maxV, hv.Magnitude)
		g += 1 / 60
	end
	local tau = crossAt - air.t0
	local real = Vector3.new(0, cross0.Y, realZ(crossAt))
	local m = BotDriver.boxMargin(BotDriver.airRoot(air, tau), facing, BotDriver.airLean(air, tau), real, 1)
	return m, maxDx, maxV
end

type Snap = { w: BotBrain.World, team: string, side: number }
-- T-229: keyed by seed + the receive in force (a ReceivePre227 row and its live twin see different rallies)
local snapCache: { [string]: Snap } = {}

-- A real 6v6 moment from MatchSim (as BlockReaim.spec): an attacker in the air under a live set.
local function takeoffSnap(seed: number): Snap
	-- T-234 re-pin pass: and the charge times, the jump float and the set (the live twin's scene moved with them)
	local key = `{seed}:{Tune.get("Receive.ArcHeight")}:{Tune.get("Receive.ArcHeightSteep")}:{Tune.get(
		"Receive.LongDistance"
	)}:{Tune.get("Spike.ChargeTime")}:{Tune.get("Set.ChargeTime")}:{Tune.get("Receive.ChargeTime")}:{Tune.get(
		"Jump.FloatTime"
	)}:{Tune.get("Jump.FloatGravityCut")}:{Tune.get("Jump.RunFloatGravityCut")}:{Tune.get("Set.MaxSpeed")}:{Tune.get(
		"Set.MaxSpeedMid"
	)}:{Tune.get("Set.LiftMid")}:{Tune.get("Set.TopLook")}:{Tune.get("Set.LiftTop")}`
	local hit = snapCache[key]
	if hit then
		return hit
	end
	local sim = MatchSim.new({ fps = 60, teamSize = 6, seed = seed, difficulty = 1 })
	local got: Snap? = nil
	sim.onFrame = function(s: any)
		local ball = s.ball
		local attacking = (s.rally :: any).possession
		if got or not ball or ball.kind ~= "Set" or attacking == nil then
			return
		end
		local a = MatchSim.checkAdapter(s)
		if a.attackerAirborne(attacking, ball.toucher) then
			local team = if attacking == "A" then "B" else "A"
			local w = a.world(team)
			local h = BotBrain.attackTakeoff(w, team)
			if h and BotBrain.predictContact(w.traj, h, w.now, BotBrain.planEnd(w.plan)) then
				-- T-140: the sim keeps mutating its own rally (possession turns over at the rally end): copy it, as planSnap does
				w.rally = table.clone(w.rally)
				got = { w = w, team = team, side = BotBrain.sideSign(team) }
			end
		end
	end
	-- R-063 fix 1: the snapshot is seed 8500's first take-off under the receive planner these rows were written on
	-- (Bot.ReceiveIntercept 0, the old exact point); the box-aware receive moves the rally to another moment
	local was = Tune.get("Bot.ReceiveIntercept")
	Tune.set("Bot.ReceiveIntercept", 0)
	local ok, err = pcall(function()
		for _ = 1, 8 do
			MatchSim.rally(sim)
			if got then
				break
			end
		end
	end)
	Tune.set("Bot.ReceiveIntercept", was)
	if not ok then
		error(err, 0)
	end
	assert(got, `no take-off under a set in 8 rallies (seed {seed})`)
	snapCache[key] = got
	return got
end

-- T-229: the take-off scenes. PINNED_SEED is seed 8500's first take-off on the pre-T-227 receive (the pinned row);
-- LIVE_SEED is found on today's receive by the same finder (first take-off under a set, Bot.ReceiveIntercept 0). Scan
-- seeds 8500-8560: the row passes on 14 (8502, 8504, 8517-8519, 8527, 8528, 8531, 8537, 8540, 8542, 8550, 8551, 8553);
-- the other 47 fail "it glides" (the crossing comes inside the read's delay window, so nothing glides; 8500 is one of
-- them on today's receive). The no-delay mutant fails the row on every passing seed.
-- T-234 re-pin pass (today's Config: charge 0.57, the T-241 jump, the T-242 set / receive; hash 1cb2ec23): 8502 fails
-- "it glides". Re-scan 8500-8560 with the same finder: the row passes on 8506, 8529, 8531, 8539, 8541, 8552 (the no-delay
-- mutant fails it on all six); twin = 8506.
local PINNED_SEED = 8500
local LIVE_SEED = 8506
local REAL_REAIM_DELAY = BotBrain.reaimDelay

local function reaimRig(snap: Snap, bodies: { [number]: Body }, glides: { string }): BotDriver.ReaimAdapter
	local attacking = if snap.team == "A" then "B" else "A"
	return {
		ball = function(): (any?, string?)
			return snap.w.traj, "Set"
		end,
		possession = function(): string?
			return attacking
		end,
		team = function(team: string): { [number]: Body }
			return if team == snap.team then bodies else {}
		end,
		world = function(_team: string): BotBrain.World
			table.insert(glides, "read")
			return snap.w
		end,
		level = function(_team: string): number
			return 1
		end,
		reaimed = function(_id: number, _fromZ: number, _toZ: number) end,
		glided = function(id: number, side: number)
			table.insert(glides, `{id} {side}`)
		end,
	}
end

-- The blockReaim row on one take-off scene (T-229: the pinned seed under ReceivePre227, a live seed on today's receive).
local function reaimRow(snap: Snap)
	local g0 = snap.w.now
	local bp = BotBrain.blockReread(snap.w, snap.team, function(_id: number): number
		return g0
	end)
	assert(bp, "a read")
	withTunes({
		["Bot.BlockGlide"] = 1,
		["Bot.BlockReaimEvery"] = 0,
		["Bot.GlideNoise"] = 0,
		-- T-116: the delay row runs at the old reaction + latency (the default is 0 + 0)
		["Bot.Reaction"] = 0.12,
		["Bot.VirtualLatency"] = 0.06,
	}, function()
		-- one blocker 4 studs off the read's crossing, its box would peak there
		local side = snap.side
		-- each arc peaks at the read's crossing at the read's charge
		local vy0 = BotBrain.launchVy(bp.charge, false)
		local t0 = bp.crossAt - BotBrain.apexTime(vy0)
		local function lone(z: number): Air
			return blockAir(side, z, t0, bp.charge)
		end
		local far = body(side, lone(bp.cross.Z + 4))
		local log: { string } = {}
		local a = reaimRig(snap, { [7] = far }, log)
		local st = BotDriver.newReaimState()
		BotDriver.blockReaim(a, st, g0)
		expect.equal(
			BotDriver.airLean(far.air :: Air, g0 - (far.air :: Air).t0),
			0,
			"nothing before the delay"
		)
		local delay = REAL_REAIM_DELAY(1)
		local g = g0
		local changedAt: number? = nil
		while g < g0 + delay + 0.1 and g < bp.crossAt do
			g += 1 / 60
			BotDriver.blockReaim(a, st, g)
			if not changedAt and #log > 0 and string.match(log[#log], "^7 ") then
				changedAt = g
			end
		end
		expect.truthy(changedAt ~= nil, "it glides")
		expect.truthy((changedAt :: number) >= g0 + delay - 1e-9, "not before reaimDelay")
		local held = (far.air :: Air).steer :: { BotDriver.AirSteer }
		-- R-184 (T-155 one ball, off tests/OldBall): the first glide is toward the crossing; on the faster ball the
		-- crossing comes 0.44 s after the read, so inside this window the blocker also re-squares (side 0) once
		-- its box is over it (seed 8500: -1 from tau 0.21, 0 from 0.31); it never steers away
		expect.truthy(held[1].target.Z < 0, "toward the crossing (-Z)")
		for i, e in held do
			expect.truthy(e.target.Z <= 0, `steer {i}: never away from the crossing ({e.target.Z})`)
		end

		-- two blockers: one under the crossing, one 4 studs off; the off one stays square
		local under = body(side, lone(bp.cross.Z))
		local beside = body(side, lone(bp.cross.Z + 4))
		local log2: { string } = {}
		local a2 = reaimRig(snap, { [1] = under, [2] = beside }, log2)
		local st2 = BotDriver.newReaimState()
		g = g0
		while g < g0 + delay + 0.1 and g < bp.crossAt do
			BotDriver.blockReaim(a2, st2, g)
			g += 1 / 60
		end
		for _, line in log2 do
			expect.truthy(not (string.match(line, "^2 [-]?1$")), `the beside blocker stays square ({line})`)
		end
	end)
	-- off (the default): no read, no steer
	local off = body(snap.side, blockAir(snap.side, bp.cross.Z + 4, g0))
	local log3: { string } = {}
	withTunes({ ["Bot.BlockGlide"] = 0, ["Bot.BlockReaimEvery"] = 0 }, function()
		local a3 = reaimRig(snap, { [3] = off }, log3)
		local st3 = BotDriver.newReaimState()
		for i = 0, 30 do
			BotDriver.blockReaim(a3, st3, g0 + i / 60)
		end
	end)
	expect.equal(#log3, 0, "BlockGlide 0: no world read, no glide")
	expect.equal((off.air :: Air).steer, nil, "no steer")
end

return function(test)
	-- T-253 B slice 3: scenes found on the bots' jump before T-253 (tests/JumpPre253: binary run / stand heights,
	-- 8 + 4c stamina, no drain or lockout). T-253 B report slice 4: with the pin lifted the row passes (825e222e); its
	-- live twin is the unpinned "(live ball)" row (seed LIVE_SEED, today's jump), whose mutant is the T-229 no-delay row.
	test = require("./JumpPre253")(test, {
		"blockReaim (BlockGlide 1): the side changes only after the read's delay; a covering mate keeps it square",
	})
	-- T-227: scenes built on the pre-T-227 pass (ArcHeight 16, 52.9 / 16.3); the taller fitted pass changes the play
	-- (set options, timing, seeds), not the logic these rows check (tests/ReceivePre227)
	test = require("./ReceivePre227")(test, {
		"blockReaim (BlockGlide 1): the side changes only after the read's delay; a covering mate keeps it square",
		"T-229 mutation: blockReaim with no read delay fails the blockReaim row (pinned)",
	})
	test("steer: a release = carry; speed bounded; linear at accel toward the target", function()
		local accel = Tune.get("Bot.AirAccel")
		local v = Vector3.new(0, 0, 24.4)
		for _, tau in { 0, 0.05, 0.1, 0.2, 0.4 } do
			local o1, v1 = JumpMath.carry(v, tau, 0.02, accel)
			local o2, v2 = JumpMath.steer(v, tau, { { at = 0.02, target = Vector3.zero } }, accel)
			expect.vecNear(o2, o1, 1e-5, `release = carry, offset at {tau} (float32)`)
			expect.vecNear(v2, v1, 1e-5, `release = carry, velocity at {tau} (float32)`)
		end
		local target = Vector3.new(0, 0, -16)
		local last = 0
		for i = 0, 40 do
			local tau = i / 60
			local _, hv = JumpMath.steer(Vector3.zero, tau, { { at = 0, target = target } }, accel)
			expect.truthy(hv.Magnitude <= 16 + 1e-5, `never past the target speed at {tau}`)
			expect.near(hv.Z, -math.min(accel * tau, 16), 1e-5, `linear at {tau} (float32)`)
			expect.truthy(hv.Magnitude >= last - 1e-5, `monotone at {tau}`)
			last = hv.Magnitude
		end
		-- a reversal goes straight through zero, at accel
		local _, hv =
			JumpMath.steer(Vector3.new(0, 0, 10), 0.1, { { at = 0, target = Vector3.new(0, 0, -10) } }, accel)
		expect.near(hv.Z, 10 - accel * 0.1, 1e-5, "reversal (float32)")
		local o0 = JumpMath.steer(Vector3.new(1, 0, 2), 0.5, {}, accel)
		expect.vecNear(o0, Vector3.new(0.5, 0, 1), 1e-6, "no segments = held")
	end)

	test("steerAir: along the net only, <= WalkSpeed, lean at the press, move one frame later", function()
		for _, side in { -1, 1 } do
			for _, dir in { -1, 1 } do
				local air = blockAir(side, 0, 10)
				local facing = BotBrain.netFacing(side)
				expect.truthy(BotDriver.steerAir(air, 10.05, dir, facing), "a new side is a change")
				expect.truthy(not (BotDriver.steerAir(air, 10.1, dir, facing)), "the held side is no change")
				local steer = (air.steer :: { BotDriver.AirSteer })[1]
				expect.near(steer.from, 0.05, 1e-9, "pressed now")
				expect.near(
					steer.at,
					0.05 + Tune.get("Bot.AirInputDelay"),
					1e-9,
					"moves one input frame later"
				)
				expect.equal(steer.target.X, 0, "never toward the net")
				expect.near(
					steer.target.Magnitude,
					Tune.get("Movement.WalkSpeed"),
					1e-9,
					"the player's air speed"
				)
				-- D (+1) = the player's right: the box's own right (TouchMath.blockBox) points the same way
				local right = facing:Cross(Vector3.yAxis)
				expect.truthy(steer.target.Z * right.Z * dir > 0, `side {dir} goes to its own side`)
				for i = 0, 50 do
					local tau = i / 60
					local root = BotDriver.airRoot(air, tau)
					expect.near(root.X, side * 1.5, 1e-12, `X unchanged at {tau}`)
					expect.truthy(math.abs(root.X) >= BotDriver.NET_MARGIN, "off the net plane")
				end
			end
		end
	end)

	test(
		"airLeanSince: 0 before the press / on a non-block arc / after landing; the side since its press",
		function()
			local air = blockAir(1, 0, 0)
			local facing = BotBrain.netFacing(1)
			expect.equal(BotDriver.airLean(air, 0.1), 0, "no glide: upright")
			BotDriver.steerAir(air, 0.1, -1, facing)
			BotDriver.steerAir(air, 0.3, 0, facing)
			expect.equal(BotDriver.airLean(air, 0.05), 0, "before the press")
			local s, since = BotDriver.airLeanSince(air, 0.1)
			expect.equal(s, -1, "on the press frame (instant)")
			expect.near(since :: number, 0.1, 1e-12, "since its press")
			expect.equal(BotDriver.airLean(air, 0.29), -1, "held")
			expect.equal(BotDriver.airLean(air, 0.3), 0, "released: upright at once")
			local s2 = air.steer :: { BotDriver.AirSteer }
			s2[#s2].side = 1
			expect.equal(BotDriver.airLean(air, air.landAt), 0, "landed: upright")
			expect.equal(BotDriver.airLean(air, -0.01), 0, "before take-off")
			local spike = table.clone(air)
			spike.block = false
			expect.equal(BotDriver.airLean(spike, 0.35), 0, "not a block arc")
		end
	)

	test("glideSide: square while the read is under the box; else toward it, lean included", function()
		for _, side in { -1, 1 } do
			local facing = BotBrain.netFacing(side)
			local air = blockAir(side, 0, 0)
			local c, crossAt = apexCross(air, 0)
			local s, m0 = BotDriver.glideSide(air, facing, 0.05, c, crossAt, 1)
			expect.equal(s, 0, "centred: square")
			expect.truthy(m0 >= Tune.get("Bot.GlideKeep"), "centred margin")
			local right = facing:Cross(Vector3.yAxis)
			for _, dir in { -1, 1 } do
				local off = Vector3.new(0, 0, right.Z * dir * 4)
				local sd, sq, mL, mR = BotDriver.glideSide(air, facing, 0.05, c + off, crossAt, 1)
				expect.equal(sd, dir, `4 studs to side {dir}: glide that way`)
				local mine = if dir < 0 then mL else mR
				local other = if dir < 0 then mR else mL
				expect.truthy(mine > sq and sq > other, "margins ordered")
				expect.truthy(mine >= -R, `the glide touches it ({mine})`)
			end
			expect.equal(
				(BotDriver.glideSide(air, facing, crossAt + 0.01, c, crossAt, 1)),
				nil,
				"past: no decision"
			)
			-- a small offset the square box still covers well stays square (no needless glide)
			local small = BotDriver.glideSide(air, facing, 0.05, c + Vector3.new(0, 0, 0.5), crossAt, 1)
			expect.equal(small, 0, "0.5 stud off: square")
		end
	end)

	test("drift row: a 3-stud drift after take-off; the glide meets it, a locked block misses", function()
		for _, side in { -1, 1 } do
			for _, sign in { -1, 1 } do
				-- 3 studs: the crossing ends inside the gliding box and outside the locked one (T-127: the locked box's
				-- edge is Block.Width / 2 = 2.9 studs out, so with the ball's radius it still grazes by 0.65 stud)
				local mOn, dx, vmax = driftRun(side, 3 * sign, true)
				local mOff = driftRun(side, 3 * sign, false)
				expect.truthy(mOn >= 0, `side {side} drift {3 * sign}: inside the gliding box ({mOn})`)
				expect.truthy(mOff < 0, `side {side} drift {3 * sign}: outside the locked box ({mOff})`)
				expect.near(dx, 0, 1e-12, "never toward the net")
				expect.truthy(vmax <= Tune.get("Movement.WalkSpeed") + 1e-5, `air speed {vmax}`)
				-- 4.5 studs (T-127, was 3.5 under the 4.6-wide box): past the locked edge + the ball's radius (3.65)
				-- by 0.85 stud, so the locked block misses it; the glide still touches the ball (its radius counted)
				local far = 4.5
				expect.truthy(
					far > Config.Block.Width / 2 + R,
					"the far drift is past the locked edge + radius"
				)
				local m2 = driftRun(side, far * sign, true)
				local m2Off = driftRun(side, far * sign, false)
				expect.truthy(m2 >= -R, `drift {far * sign}: the glide touches ({m2})`)
				expect.truthy(m2Off < -R, `drift {far * sign}: the locked block misses ({m2Off})`)
			end
		end
		-- no drift: the glide never moves (stays square the whole flight)
		local m0 = driftRun(1, 0, true)
		expect.truthy(m0 >= Tune.get("Bot.GlideKeep"), "no drift: square")
	end)

	local REAIM_ROW =
		"blockReaim (BlockGlide 1): the side changes only after the read's delay; a covering mate keeps it square"
	test(REAIM_ROW, function()
		reaimRow(takeoffSnap(PINNED_SEED))
	end)
	test(`{REAIM_ROW} (live ball)`, function()
		reaimRow(takeoffSnap(LIVE_SEED))
	end)
	-- T-229 mutant: the driver re-aims with no read delay (BotBrain.reaimDelay -> 0; the row keeps the real delay)
	for _, which in { "pinned", "live ball" } do
		test(`T-229 mutation: blockReaim with no read delay fails the blockReaim row ({which})`, function()
			local was = BotBrain.reaimDelay
			BotBrain.reaimDelay = function(_d: number): number
				return 0
			end
			local ok = pcall(reaimRow, takeoffSnap(if which == "pinned" then PINNED_SEED else LIVE_SEED))
			BotBrain.reaimDelay = was
			expect.truthy(not ok, "the no-delay mutant is caught")
		end)
	end

	test(
		"the Stillpoint map moves a gliding bot blocker exactly as its arc (lean + steer in the payload)",
		function()
			for _, side in { -1, 1 } do
				local facing = BotBrain.netFacing(side)
				local air = blockAir(side, 4, 0)
				BotDriver.steerAir(air, 0.05, -1, facing)
				BotDriver.steerAir(air, 0.2, 1, facing)
				for _, t in { 0.1, 0.2 + 1 / 120, 0.25 } do
					local tau = t - air.t0
					local pos = BotDriver.airRoot(air, tau)
					local vy = BotBrain.vyAfter(air.vy0, tau, air.run)
					local _, hv = BotDriver.airCarry(air, tau)
					local lean, steer = BotDriver.glideView(air, t)
					local payload = {
						["7"] = {
							pos = pos,
							vel = hv + Vector3.new(0, vy, 0),
							facing = facing,
							airborne = true,
							block = true,
							standY = STAND,
							lean = if lean ~= 0 then lean else nil,
							steer = steer,
						},
					}
					local defs =
						StillpointMath.defendersFromPayload(payload, -side, t, BotBrain.gravityParams())
					expect.equal(#defs, 1, "one defender")
					expect.equal(defs[1].lean, BotDriver.airLean(air, tau), `lean at {t}`)
					local prepared = StillpointMath.prepare(defs, 0)
					local cf = TouchMath.blockBox(CFrame.lookAt(pos, pos + facing), 1, lean)
					expect.vecNear(prepared[1].boxes[1].cframe.Position, cf.Position, 1e-6, "the leaned box")
					for _, dt in { 0, 0.02, 0.05, 0.1, 0.2 } do
						if tau + dt < air.landAt then
							local want = BotDriver.airRoot(air, tau + dt) - pos
							local got = StillpointMath.offsetAt(prepared[1], dt)
							expect.vecNear(got, want, 1e-4, `side {side} t {t} +{dt}: map offset = arc`)
						end
					end
				end
			end
			-- untrusted shapes: anything malformed is the plain motion
			for _, bad in
				{
					{},
					{ { at = -1, target = Vector3.zero } },
					{ { at = 0 / 0, target = Vector3.zero } },
					{ { at = 0.1, target = Vector3.zero }, { at = 0.05, target = Vector3.zero } },
					{ { at = 0, target = 3 } },
					{ { at = 0, target = Vector3.new(math.huge, 0, 0) } },
					"x",
				}
			do
				expect.equal(StillpointMath.parseSteer(bad), nil, "malformed steer dropped")
			end
			local ok = StillpointMath.parseSteer({ { at = 0, target = Vector3.new(0, 5, 16) } })
			expect.vecNear((ok :: any)[1].target, Vector3.new(0, 0, 16), 1e-12, "flat target")
		end
	)

	-- R-089: the map judges the whole path after the freeze with the freeze-time lean. That is exact when no pressed
	-- input changes the lean later: steerAir's lean acts at the press (from = the press time, never ahead), so at
	-- any game time t every entry already in the arc has from <= t - t0 and the lean glideView reports at t is the
	-- lean the arc holds for the rest of the flight unless a new press comes. (A new press after the freeze is a new
	-- read, like a human pressing A / D after it; the sweep measured 0 of them after the hitter's contact,
	-- tools/glide_timing.) Mutation: the lean at the move (`from` = press + AirInputDelay) fails the row.
	test(
		"R-089: the freeze-time lean is the arc's lean for the rest of the flight (no pending side)",
		function()
			for _, side in { -1, 1 } do
				local facing = BotBrain.netFacing(side)
				local air = blockAir(side, 0, 3)
				local presses = { { 3.0, 1 }, { 3.12, -1 }, { 3.2 + 1 / 120, 0 }, { 3.31, 1 } }
				for _, p in presses do
					local g, s = p[1], p[2]
					BotDriver.steerAir(air, g, s, facing)
					for _, e in air.steer :: { BotDriver.AirSteer } do
						expect.truthy(
							e.from <= g - air.t0 + 1e-12,
							`side {side}: entry from {e.from} pressed by {g}`
						)
					end
					local lean = BotDriver.glideView(air, g)
					expect.equal(lean, s, `side {side}: the lean at the press {g}`)
					-- until the next press, every later instant holds the freeze-time lean
					local nextG = air.t0 + air.landAt
					for _, q in presses do
						if q[1] > g then
							nextG = math.min(nextG, q[1])
						end
					end
					for k = 0, 10 do
						local t = g + (nextG - g) * k / 10 - 1e-9
						if t >= g and t - air.t0 < air.landAt then
							expect.equal(BotDriver.airLean(air, t - air.t0), lean, `side {side}: held at {t}`)
						end
					end
				end
			end
		end
	)

	test(
		"A-077 item 2: a recorded Block touch carries the lean held at the contact (= the blocker's last logged glide side)",
		function()
			-- A-077 item 1: the T-104 part 1 attack choice (bb7a0293's match). T-127: seed 8504 (was 8500, whose 7 blocks
			-- are all square under the 5.8 x 6.8 box: the wider box covers its drifts without a glide); 10 blocks, 4 leaned
			local rec
			local savedTie, savedRetry = Tune.get("Bot.RunSpeedTie"), Tune.get("Bot.RunRetryFull")
			Tune.set("Bot.RunSpeedTie", 0.6)
			Tune.set("Bot.RunRetryFull", 0)
			local ok, err = pcall(function()
				rec = MatchRecord.record({ seed = 8504, fps = 60, difficulty = 1, teamSize = 6 } :: any, 40)
			end)
			Tune.set("Bot.RunSpeedTie", savedTie)
			Tune.set("Bot.RunRetryFull", savedRetry)
			assert(ok, err)
			expect.equal(rec.err, nil)
			local events = MatchRecord.decodeAll(rec.lines)
			-- each bot's last glide side this rally, with its frame. T-153: a rally can hold several block jumps by one bot
			-- (seed 8504's rally 24: bot 5 glides at frame 13142 on a block jump that touches nothing, then blocks square at
			-- 16800), and jumps aren't logged, so a glide counts only for a contact within one jump's air time of it.
			local side: { [number]: { side: number, frame: number } } = {}
			local AIR_FRAMES = 2 * 60 -- 2 s at fps 60: longer than any jump (checked here on the highest one)
			do
				local BotBrain = require("../src/shared/BotBrain")
				local JumpMath = require("../src/shared/JumpMath")
				local gp = BotBrain.gravityParams()
				local longest = JumpMath.airTime(Config.Jump.RunMaxHeight, gp.g, gp.w, gp.c)
				expect.truthy(
					longest > 0.5 and longest * 60 < AIR_FRAMES,
					`running full jump air time {longest} s`
				)
			end
			local blocks, leaned, compared = 0, 0, 0
			for _, e in events do
				if e.ev == "rally" then
					side = {}
				elseif e.ev == "glide" then
					side[e.who] = { side = e.side, frame = e.frame }
				elseif e.ev == "touch" and e.accepted then
					if e.kind == "Block" then
						blocks += 1
						expect.truthy(e.lean == -1 or e.lean == 0 or e.lean == 1, `lean {e.lean}`)
						-- an in-air change is logged (`glide`); the take-off choice is not, so only a logged side is compared
						local g = side[e.who]
						if g ~= nil and e.frame - g.frame <= AIR_FRAMES then
							compared += 1
							expect.equal(e.lean, g.side, `block by {e.who} at frame {e.frame}`)
						end
						if e.lean ~= 0 then
							leaned += 1
						end
					else
						expect.equal(e.lean, nil, `{e.kind} carries no lean`)
					end
				end
			end
			expect.truthy(blocks >= 3, `block touches {blocks}`)
			expect.truthy(leaned >= 1, `leaned block touches {leaned}`)
			expect.truthy(compared >= 1, `blocks with a glide in the same jump {compared}`)
		end,
		{ slow = true }
	)

	test("default: Bot.BlockGlide 1 (measured at 60 x set); Bot.RunFullSpike deleted (T-171.1)", function()
		expect.equal(Config.Bot.BlockGlide, 1, "ships on")
		expect.equal(
			(Config.Bot :: any).RunFullSpike,
			nil,
			"the killed full-spike probe is gone (A-072 note, A-168)"
		)
	end)
end
