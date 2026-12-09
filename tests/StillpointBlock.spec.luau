--!strict
-- T-130 (human 7:5x PM Nov 30: "check to make sure that using the ability doesnt bypass blocks"): a Stillpoint pick's
-- spike is blocked exactly like a normal spike on the same path.
--
-- The server path under test (TouchService): a pick calls StillpointSpike(contact, gameT, target, side, power) right
-- after GameClock.unfreeze; it builds TouchMath.buildSpikeTo(contact, target, power, side, gameT) and runs the same
-- resolveBlock as a normal spike: BlockResolve.newPending(traj, kind, gameT, gameT, -side, MaxRewind, HitSweepTime),
-- then BlockResolve.advance every Heartbeat on the blockers' history (record() takes no sample while the world is
-- frozen, so game time skips the freeze; the roots are held, so a blocker's arc resumes where it stopped).
--
-- Scene (real Config): side A's hitter at contact C spikes at full power (Spike.MaxSpeed, 140) toward a target deep in
-- side B. One side-B blocker at X = 1 facing the net, block held, on a real jump arc (JumpMath.rootAt with the bots'
-- gravity / float: BotBrain.gravityParams) from a standing root at FLOOR_Y. The server samples its root every 1/60 s
-- of real time; a freeze from real time F lasting D stops the samples and game time (F is not on a frame).
-- Rows (task T-130): (a) a blocker in the air before the freeze, (b) one rising during the freeze (box still under the
-- path at the freeze, in it when the ball arrives), (c) one descending during the freeze that a 2 s real-time freeze
-- would have landed, (d) a pick whose straight launch line passes over the box but whose real (dropping) path enters it.
-- Each row: blocked after the freeze == blocked with no freeze (the normal spike on the same path at the same game
-- time), same blocker, same entry time, same Block trajectory; and the coverage map (StillpointMath, the R-042 motion)
-- calls the same path "block". Mutations: the blocker moving through the freeze in real time (roots not held) and the
-- resolve starting after the frozen interval (the freeze counted as game time) both let (b) / (c) / (a) through.
-- Bots (MatchSim, slow row): every pick whose real path touched an active block box (MatchSim's map-vs-reality check,
-- pickContacts: p.touched == "block") must end in the defenders' Block: never a landing, a net ball or another touch.
-- MatchSim's own Checks.pick only checks the map against the geometry, not that the touch then happened.
-- PickBlock (the tools/pick_block_share counter): the counting rows.
local BlockResolve = require("../src/shared/BlockResolve")
local BotBrain = require("../src/shared/BotBrain")
local Config = require("../src/shared/Config")
local JumpMath = require("../src/shared/JumpMath")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local PickBlock = require("./PickBlock")
local StillpointMath = require("../src/shared/StillpointMath")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")
local expect = require("./expect")

local FRAME = 1 / 60
local STEP = Config.Net.HitSweepTime
local MAX_REWIND = Config.Net.MaxRewind
local RADIUS = Config.Ball.Diameter / 2
local FLOOR_Y = 3 -- standing root height of the blocker (any value: the arc is relative to it)
local VY0 = 50 -- take-off speed (studs/s)
local R0 = 1000 -- real time of the first sample
local F = R0 + 0.3 + 0.37 * FRAME -- real (and game) time of the freeze instant, off the frame grid
local D_ALIGNED = 78 * FRAME -- a freeze of a whole number of frames (1.3 s): post-freeze samples keep their phase
local D_OFF = 1.3071 -- one that shifts the sample phase
local SIDE = -1 -- the hitter's court (A); the blocker defends +1
local BLOCKER_X = 1
local CONTACT = Vector3.new(-8, 16, 2)
local TARGET = Vector3.new(20, 0, 4)

local gp = BotBrain.gravityParams()

-- The blocker's root height above FLOOR_Y, tau s after take-off (0 before take-off and after landing).
local function rise(tau: number): number
	if tau <= 0 then
		return 0
	end
	local p =
		JumpMath.rootAt(Vector3.new(0, FLOOR_Y, 0), Vector3.new(0, VY0, 0), tau, gp.g, gp.w, gp.c, FLOOR_Y)
	return p.Y - FLOOR_Y
end
local AIR = JumpMath.timeToLand(0, VY0, gp.g, gp.w, gp.c)

local function spikePath(t0: number): Trajectory.Trajectory
	local traj = TouchMath.buildSpikeTo(CONTACT, TARGET, 1, SIDE, t0)
	assert(traj, "scene: the pick has a legal path")
	return traj
end

-- Time (from the contact) the path reaches X = x.
local function timeAtX(traj: Trajectory.Trajectory, x: number): number
	local lo, hi = 0, 2
	for _ = 1, 60 do
		local m = (lo + hi) / 2
		if Trajectory.positionAt(traj, traj.t0 + m).X < x then
			lo = m
		else
			hi = m
		end
	end
	return lo
end

local PATH0 = spikePath(0)
local FACE_X = BLOCKER_X - 0.6 - Config.Block.Depth / 2 - RADIUS -- the ball centre enters the box here (upright)
local LEAD = timeAtX(PATH0, FACE_X) -- s from the contact to the box face
local BALL = Trajectory.positionAt(PATH0, LEAD)
local Z = BALL.Z
-- The ball centre is inside the (radius-grown) box's height span when the root is in [LOW, HIGH] above FLOOR_Y.
local BOX_BOTTOM = Tune.get("Block.BoxUp") - Tune.get("Block.Height") / 2 -- box bottom relative to the root
local LOW = BALL.Y - (Tune.get("Block.BoxUp") + Tune.get("Block.Height") / 2) - RADIUS - FLOOR_Y
local HIGH = BALL.Y - BOX_BOTTOM + RADIUS - FLOOR_Y

-- tau on the rising (dir 1) or falling (dir -1) branch where rise(tau) = h.
local function tauAt(h: number, dir: number): number
	local peakLo, peakHi = 0, AIR
	for _ = 1, 60 do -- the peak: the arc's maximum (ternary search)
		local a, b = peakLo + (peakHi - peakLo) / 3, peakHi - (peakHi - peakLo) / 3
		if rise(a) < rise(b) then
			peakLo = a
		else
			peakHi = b
		end
	end
	local peak = (peakLo + peakHi) / 2
	local lo, hi = if dir > 0 then 0 else peak, if dir > 0 then peak else AIR
	for _ = 1, 60 do
		local m = (lo + hi) / 2
		if (rise(m) < h) == (dir > 0) then
			lo = m
		else
			hi = m
		end
	end
	return (lo + hi) / 2
end

type Sample = { time: number, y: number, airborne: boolean }

-- The server's history of the blocker (TouchService.record + serverSampleAt): one sample per real frame, none while
-- frozen. `takeoff` is in game time. `held` = the root is held during the freeze (its arc runs on game time); false =
-- the mutation: it keeps moving in real time.
local function history(takeoff: number, d: number, held: boolean, untilReal: number): { Sample }
	local out = {}
	local k = 0
	while true do
		local r = R0 + k * FRAME
		k += 1
		if r > untilReal then
			break
		end
		local frozen = d > 0 and r >= F and r < F + d
		if not frozen then
			local game = if d > 0 and r >= F + d then r - d else r
			local bodyClock = if held then game else r
			local tau = bodyClock - takeoff
			table.insert(out, { time = game, y = FLOOR_Y + rise(tau), airborne = tau > 0 and tau < AIR })
		end
	end
	return out
end

local function sampleAt(samples: { Sample }, t: number): Sample?
	local newest = samples[#samples]
	if not newest then
		return nil
	end
	if t >= newest.time then
		return newest
	end
	for i = #samples - 1, 1, -1 do
		local a = samples[i]
		if a.time <= t then
			local b = samples[i + 1]
			local alpha = (t - a.time) / (b.time - a.time)
			return { time = t, y = a.y + (b.y - a.y) * alpha, airborne = a.airborne or b.airborne }
		end
	end
	return samples[1]
end

local function rootCF(y: number): CFrame
	local p = Vector3.new(BLOCKER_X, y, Z)
	return CFrame.lookAt(p, p - Vector3.xAxis)
end

type Outcome = { hit: BlockResolve.Hit?, applied: BlockResolve.Applied?, unfreezeReal: number }

-- The server's resolve for a spike whose path starts at game time F (a pick: called at the unfreeze, real F + d; a
-- normal spike: d = 0), stepped every real frame after it on the samples taken so far. `fromShift` = the mutation that
-- counts the frozen interval as game time (the walk starts d later).
local function serve(takeoff: number, d: number, held: boolean, fromShift: number?): Outcome
	local traj = spikePath(F)
	local untilReal = F + d + 0.5
	local all = history(takeoff, d, held, untilReal)
	local from = F + (fromShift or 0)
	local p = BlockResolve.newPending(traj, "Spike", from, from, -SIDE, MAX_REWIND, STEP)
	local visible: { Sample } = {}
	local blockers: { BlockResolve.Blocker } = {
		{
			id = 7,
			rootAt = function(t: number): CFrame?
				local s = sampleAt(visible, t)
				return if s then rootCF(s.y) else nil
			end,
			heldAt = function(_t: number): boolean
				return true
			end,
			airborneAt = function(t: number): boolean
				local s = sampleAt(visible, t)
				return s ~= nil and s.airborne
			end,
			hitboxMult = function(_t: number): number
				return 1
			end,
		},
	}
	local hooks: BlockResolve.Hooks = {
		zone = function()
			return nil
		end,
		spend = function()
			return 1
		end,
		addTouch = function() end,
	}
	local real = F + d -- the unfreeze (or the normal spike's acceptance)
	local nextSample = 1
	while real <= untilReal and not p.done do
		while
			all[nextSample]
			and all[nextSample].time <= (if real >= F + d and d > 0 then real - d else real)
		do
			table.insert(visible, all[nextSample])
			nextSample += 1
		end
		local now = if real >= F + d and d > 0 then real - d else real
		local newest = visible[#visible]
		local hit = BlockResolve.advance(p, blockers, function(_id: number): (number, number?)
			return BlockResolve.coverage(if newest then newest.time else -math.huge, nil, now, MAX_REWIND)
		end, STEP)
		if hit then
			return {
				hit = hit,
				applied = BlockResolve.applyHit(traj, "Spike", hit, blockers, hooks),
				unfreezeReal = F + d,
			}
		end
		real += FRAME
	end
	return { hit = nil, applied = nil, unfreezeReal = F + d }
end

-- The coverage map's view of the same blocker at the freeze (R-042 motion: it resumes its arc after the unfreeze).
local function mapReason(takeoff: number): string?
	local tau = F - takeoff
	local airborne = tau > 0 and tau < AIR
	local def: StillpointMath.Defender = {
		root = rootCF(FLOOR_Y + rise(tau)),
		block = airborne,
		receive = not airborne,
		hitboxMult = 1,
		motion = if airborne
			then {
				vel = Vector3.new(0, JumpMath.vyAfter(VY0, tau, gp.g, gp.w, gp.c), 0),
				g = gp.g,
				w = gp.w,
				c = gp.c,
				floorY = FLOOR_Y,
			}
			else nil,
	}
	return StillpointMath.pathCoveredBy(spikePath(0), { def }, Config.Techniques.Stillpoint.PathSegments)
end

-- Pick (freeze d) vs normal spike (no freeze), same path, same game time, held roots.
local function same(label: string, takeoff: number, d: number)
	local pick = serve(takeoff, d, true)
	local normal = serve(takeoff, 0, true)
	expect.truthy(normal.hit, `{label}: the normal spike is blocked (scene premise)`)
	expect.truthy(pick.hit, `{label}: the Stillpoint pick is blocked`)
	local ph, nh = pick.hit :: BlockResolve.Hit, normal.hit :: BlockResolve.Hit
	expect.equal(ph.id, nh.id, `{label}: same blocker`)
	local tol = if d == D_ALIGNED then 1e-6 else FRAME
	expect.near(ph.t, nh.t, tol, `{label}: same entry time (game)`)
	local pa, na = pick.applied :: BlockResolve.Applied, normal.applied :: BlockResolve.Applied
	expect.truthy(pa and na, `{label}: both Blocks applied`)
	expect.equal(pa.wipe, na.wipe, `{label}: same wipe flag`)
	if d == D_ALIGNED then
		expect.near((pa.traj.v0 - na.traj.v0).Magnitude, 0, 1e-4, `{label}: same Block v_out`)
	end
end

return function(test)
	-- T-253 B slice 4 (A-254): scenes found on the threat read before A-254 (tests/ReadPre254: Bot.ReadTiming 0, every
	-- read at Bot.ReadCharge); live twin: the row's "(today's read)" (T-253 B report slice 5, by the row)
	test = require("./ReadPre254")(test, {
		"MatchSim mutation: the defenders' Block read as another touch -> the check reports every boxed pick",
	})
	test(
		"scene: the path reaches the blocker's face ~0.06 s after contact, the box's height window is inside the arc",
		function()
			expect.truthy(LEAD > 0.03 and LEAD < 0.1, `lead {LEAD}`)
			expect.truthy(
				LOW > 0 and LOW < rise(AIR / 2) - 2,
				`the blocker can rise into the path (LOW {LOW})`
			)
			expect.truthy(AIR > 0.3 and AIR < D_ALIGNED, `air time {AIR} shorter than the freeze`)
		end
	)

	test(
		"(a) blocker in the air before the freeze (near its peak): pick == normal spike, map = block",
		function()
			local takeoff = F - AIR / 2
			expect.truthy(rise(F - takeoff) > LOW + 0.5, "premise: box covers the path at the freeze")
			for _, d in { D_ALIGNED, D_OFF } do
				same(`(a) d={d}`, takeoff, d)
			end
			expect.equal(mapReason(takeoff), "block", "map: block")
		end
	)

	test(
		"(b) blocker rising during the freeze (box under the path at the freeze): blocked after it, map = block",
		function()
			-- At the freeze its rise is 1 stud short of the path; LEAD later it is in.
			local tau0 = tauAt(LOW - 1, 1)
			local takeoff = F - tau0
			expect.truthy(rise(tau0 + LEAD) > LOW, "premise: in the path when the ball arrives")
			local topAtFreeze = FLOOR_Y + rise(tau0) + Tune.get("Block.BoxUp") + Tune.get("Block.Height") / 2
			expect.truthy(
				BALL.Y - RADIUS > topAtFreeze + 0.9,
				"premise: at the face the ball passes over the box where it stands at the freeze"
			)
			for _, d in { D_ALIGNED, D_OFF } do
				same(`(b) d={d}`, takeoff, d)
			end
			expect.equal(mapReason(takeoff), "block", "map (R-042 motion): block")
			-- Mutation: the blocker keeps moving in real time through the freeze (roots not held) -> it has landed.
			expect.equal(serve(takeoff, D_ALIGNED, false).hit, nil, "mutation (not held): bypass")
			-- Mutation: the frozen interval counted as game time (resolve from F + d) -> nothing to resolve.
			expect.equal(
				serve(takeoff, D_ALIGNED, true, D_ALIGNED).hit,
				nil,
				"mutation (freeze counted): bypass"
			)
		end
	)

	test(
		"(c) blocker descending through the freeze (a real-time freeze would land it): blocked, map = block",
		function()
			local tau0 = tauAt(LOW + 2, -1)
			local takeoff = F - tau0
			expect.truthy(rise(tau0 + LEAD) > LOW, "premise: still in the path when the ball arrives")
			expect.truthy(tau0 + D_ALIGNED > AIR, "premise: a real-time freeze would have landed it")
			for _, d in { D_ALIGNED, D_OFF } do
				same(`(c) d={d}`, takeoff, d)
			end
			expect.equal(mapReason(takeoff), "block", "map (R-042 motion): block")
			expect.equal(serve(takeoff, D_ALIGNED, false).hit, nil, "mutation (not held): bypass")
		end
	)

	test(
		"(a) mutation: resolve from after the frozen interval misses a blocker that was up all along",
		function()
			expect.equal(
				serve(F - AIR / 2, D_ALIGNED, true, D_ALIGNED).hit,
				nil,
				"mutation (freeze counted): bypass"
			)
		end
	)

	test(
		"(d) the straight chord contact -> landing passes under the box, the real (arched) path enters it",
		function()
			-- A stationary held blocker with its box bottom (grown by the ball radius) halfway between the chord and the real
			-- path at the face: the map's straight-chord view would miss it, the real path does not.
			local landT, landPos = Trajectory.landing(PATH0, 0.75)
			local chordY = CONTACT.Y
				+ (landPos.Y - CONTACT.Y) * (FACE_X - CONTACT.X) / (landPos.X - CONTACT.X)
			local realY = BALL.Y
			expect.truthy(
				realY - chordY > 0.1,
				`premise: the path arches {realY - chordY} studs above the chord`
			)
			local rootY = (chordY + realY) / 2 + RADIUS - BOX_BOTTOM -- box bottom - radius halfway between them
			local root = rootCF(rootY)
			expect.equal(
				TouchMath.blockSweepFraction(CONTACT, landPos, root, 1, 0, 0),
				nil,
				`premise: the straight chord misses the box (flight {landT})`
			)
			local blocker: BlockResolve.Blocker = {
				id = 9,
				rootAt = function(_t: number): CFrame?
					return root
				end,
				heldAt = function(_t: number): boolean
					return true
				end,
				airborneAt = function(_t: number): boolean
					return true
				end,
				hitboxMult = function(_t: number): number
					return 1
				end,
			}
			local traj = spikePath(F)
			local hit = BlockResolve.resolve(traj, F, F + 0.5, { blocker }, STEP)
			expect.truthy(hit, "the real path is blocked")
			expect.near((hit :: BlockResolve.Hit).t - F, LEAD, 2 * STEP, "near the face")
			local def: StillpointMath.Defender =
				{ root = root, block = true, receive = false, hitboxMult = 1 }
			expect.equal(
				StillpointMath.pathCoveredBy(spikePath(0), { def }, Config.Techniques.Stillpoint.PathSegments),
				"block",
				"map: block (no open cell behind the box)"
			)
		end
	)

	test("PickBlock: normal / blue / red attacks, blocked by the other team's next touch only", function()
		local t = PickBlock.new()
		PickBlock.add(t, {
			{ ev = "touch", kind = "Spike", team = "A", accepted = true }, -- normal, blocked
			{ ev = "touch", kind = "Block", team = "B", accepted = false }, -- a rejected request doesn't count
			{ ev = "touch", kind = "Block", team = "B", accepted = true },
			{ ev = "touch", kind = "Spike", team = "B", accepted = true, pickBlue = true }, -- blue pick, dug
			{ ev = "touch", kind = "Receive", team = "A", accepted = true },
			{ ev = "touch", kind = "Spike", team = "A", accepted = true, pickBlue = false }, -- red pick, landed
			{ ev = "point", team = "A" },
			{ ev = "touch", kind = "Spike", team = "A", accepted = true, serve = true }, -- a jump serve: not an attack
			{ ev = "touch", kind = "Block", team = "B", accepted = true },
			{ ev = "touch", kind = "Spike", team = "B", accepted = true, pickBlue = true }, -- blue pick, blocked
			{ ev = "touch", kind = "Block", team = "A", accepted = true },
			{ ev = "touch", kind = "Spike", team = "A", accepted = true }, -- normal, own-team "Block" can't count
			{ ev = "touch", kind = "Block", team = "A", accepted = true },
		})
		expect.equal(t.normal.n, 2, "normal attacks")
		expect.equal(t.normal.blocked, 1, "normal blocked")
		expect.equal(t.pickBlue.n, 2, "blue picks")
		expect.equal(t.pickBlue.blocked, 1, "blue blocked")
		expect.equal(t.pickRed.n, 1, "red picks")
		expect.equal(t.pickRed.blocked, 0, "red blocked")
		local p, lo, hi = PickBlock.share({ n = 100, blocked = 20 })
		expect.near(p, 0.2, 1e-12, "share")
		expect.near(lo, 0.1333, 1e-3, "Wilson low")
		expect.near(hi, 0.2888, 1e-3, "Wilson high")
	end)

	-- The bots' pick check over `seeds` x `rallies`. `drop` (mutation): the check reads the defenders' Block on a pick
	-- as some other touch (what a pass-through looks like in the events).
	local function botPicks(seeds: { number }, rallies: number, drop: boolean)
		local boxed, blocked = 0, 0
		local bypass: { string } = {}
		local share = PickBlock.new()
		for _, seed in seeds do
			local sim = MatchSim.new({
				fps = 60,
				teamSize = 6,
				seed = seed,
				practice = true,
				stillpointChance = 1,
				record = true,
			})
			local function teamOf(id: number): string?
				for _, b in sim.bots do
					if b.id == id then
						return b.team
					end
				end
				return nil
			end
			sim.onEvent = function(line: string)
				local p = sim.pick
				if not p or p.touched ~= "block" or p.done then
					return
				end
				local e = MatchLog.decode(line)
				if drop and e.kind == "Block" then
					e.kind = "Dig"
				end
				if e.ev == "touch" and e.accepted ~= false then
					boxed += 1
					if e.kind == "Block" and e.team ~= teamOf(p.hitter) then
						blocked += 1
					else
						table.insert(bypass, `seed {seed} t {e.t}: next touch {e.kind} by {e.team}`)
					end
				elseif e.ev == "land" or e.ev == "net" then
					boxed += 1
					table.insert(bypass, `seed {seed} t {e.t}: {e.ev} without a block`)
				end
			end
			for _ = 1, rallies do
				MatchSim.rally(sim)
			end
			local events = {}
			for _, line in sim.events :: { string } do
				table.insert(events, MatchLog.decode(line))
			end
			PickBlock.add(share, events)
		end
		return boxed, blocked, bypass, share
	end

	test(
		"MatchSim (bots, 6v6, Stillpoint on every ready attack): a pick that touched a block box is always blocked",
		function()
			local boxed, blocked, bypass, share = botPicks({ 1, 2 }, 30, false)
			expect.equal(#bypass, 0, `picks through a block box: {table.concat(bypass, "; ")}`)
			expect.truthy(boxed >= 5, `enough boxed picks to mean something ({boxed})`)
			expect.equal(blocked, boxed, "every boxed pick blocked")
			expect.truthy(share.pickBlue.n + share.pickRed.n >= 30, "picks counted")
			expect.equal(
				share.pickRed.blocked,
				0,
				"a red (open) pick is never blocked by a stationary-at-the-map blocker"
			)
		end,
		{ slow = true }
	)

	local function blockReadMutantRow()
		local boxed, _, bypass = botPicks({ 1 }, 15, true)
		expect.truthy(boxed > 0, "boxed picks")
		expect.equal(#bypass, boxed, `bypass caught ({#bypass} of {boxed})`)
		print(`    boxed picks {boxed}, reported {#bypass}`)
	end
	test(
		"MatchSim mutation: the defenders' Block read as another touch -> the check reports every boxed pick",
		blockReadMutantRow,
		{ slow = true }
	)
	-- T-253 B report slice 5: the row above keeps its ReadPre254 pin; its live twin runs the same body on today's read
	-- (825e222e, seed 1, 15 rallies: 10 boxed picks, all 10 reported by the check). Mutant (by hand): the check fed the
	-- real events (drop false) reports 0 of the 10, so the row fails.
	test(
		"MatchSim mutation: the defenders' Block read as another touch -> the check reports every boxed pick (today's read)",
		blockReadMutantRow,
		{ slow = true }
	)
end
