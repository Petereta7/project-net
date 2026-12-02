--!strict
-- T-148 step 1: the defence's block / dig timing against an early or unplanned attacker (offline trace, no game change).
-- Scenes (6v6, team A attacks, team B defends, MatchSim.drill from constructed lead touches; Stillpoint off):
--   midF     a low set from A's setter target to the far pin (tempo Quick / Medium), hit by A's front-row MIDDLE at the
--            first contact its planner finds at or after F of the set's flight (F = 0.3 / 0.5 / 0.7): a scripted
--            attacker (its task is planAttack's plan at that contact; nobody else on A attacks: the other hitters and
--            the setter stand)
--   pin      the same set hit by the pin hitter at its own planned contact (the control: the set's destination)
--   quick    a Quick set to the middle's point at the net, hit by the middle at the first contact it can make
--   ape      a tight pass (Receive) to above the net band, attacked on touch 2 by A's front-row middle (the setter stands)
-- Per scene the trace records (game time, s after the lead touch):
--   * the defence's plan read (BotBrain.assign's block read: `blockplan` readTc / readHitter) and each re-read
--     (BotBrain.blockReread, wrapped: the read's crossing time and spot)
--   * when the defence first saw an attacker in the air (BotBrain.attackTakeoff, wrapped) and its take-off commit
--     (BotBrain.commitDefence, wrapped)
--   * each B blocker: the first frame it holds a `block` task, its planned jump, its real take-off, its height and
--     vertical speed at the spike contact (rising / apex / falling), the box top then vs the ball
--   * the hitter's real take-off and contact, and what happened next (block touch, dig touch by B, landing)
--   * the digger nearest the unblocked landing at the contact and its distance; whether its task was a dig read.
-- Usage: lune run tools/block_trace [fps] [seed]
local process = require("@lune/process")
local Loader = require("../tests/Loader")
if Loader.boot() then
	return
end
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("../tests/MatchSim")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local FPS = tonumber(process.args[1]) or 60
local SEED = tonumber(process.args[2]) or 14800

local STAND = BotBrain.STANDING_Y
local SET_Y = 6.0
local PASS_Y = 5.6

type Bot = MatchSim.Bot
type Sim = MatchSim.Sim

local function sideOf(team: string): number
	return BotBrain.sideSign(team)
end

-- A's members at rotation 1 (server slot 1 in position 1): id, role, court position.
local function frontOf(sim: Sim, team: string, role: string): Bot?
	for _, b in sim.bots do
		local pos = BotTeam.courtPosition(b.slot, 1, 6)
		if b.team == team and b.role == role and BotTeam.isFront(pos) then
			return b
		end
	end
	return nil
end

local function byRole(sim: Sim, team: string, role: string): Bot
	for _, b in sim.bots do
		if b.team == team and b.role == role then
			return b
		end
	end
	error(`no {role} on {team}`)
end

-- The wrapped reads (set per scene).
local hooks: { [string]: any } = {}
local origReread = BotBrain.blockReread
local origTakeoff = BotBrain.attackTakeoff
local origCommit = BotBrain.commitDefence
local origAssign = BotBrain.assign
BotBrain.assign = function(w: any, team: string, ready: any): any
	if hooks.assign then
		hooks.assign(w, team)
	end
	return origAssign(w, team, ready)
end
BotBrain.blockReread = function(w: any, team: string, takeoffAt: any): any
	local bp = origReread(w, team, takeoffAt)
	if hooks.reread then
		hooks.reread(w, team, bp)
	end
	return bp
end
BotBrain.attackTakeoff = function(w: any, team: string): any
	local h = origTakeoff(w, team)
	if hooks.takeoff then
		hooks.takeoff(w, team, h)
	end
	return h
end
BotBrain.commitDefence = function(w: any, team: string, hitter: any, blocking: any): any
	if hooks.commit then
		hooks.commit(w, team, hitter)
	end
	return origCommit(w, team, hitter, blocking)
end

-- The scripted attacker's task: planAttack's first plan (running or standing, the earlier contact) at or after `fromT`.
local function forcedAttack(
	sim: Sim,
	b: Bot,
	traj: Trajectory.Trajectory,
	fromT: number,
	untilT: number,
	preset: number
): BotBrain.Task?
	local facing = BotBrain.netFacing(b.side)
	local view: BotBrain.BotView = {
		id = b.id,
		team = b.team,
		side = b.side,
		pos = b.pos,
		facing = b.facing,
		airborne = false,
		busy = false,
		stamina = b.stamina.value,
		role = b.role,
		slot = b.slot,
	}
	-- a human who called the play doesn't wait a bot's reaction after the touch: the plan's clock starts one reaction
	-- earlier, so the charge may start on the touch's frame (never before it)
	-- `preset` > 0: the human started earlier still (a quick hitter charging before the set touch): standing only, and
	-- the body is put at its take-off with the charge already held (below)
	local now = sim.game - BotLimits.reaction() - preset
	local base = now + BotLimits.reaction() + 0.2
	local phase = math.max(0, fromT - base)
	local best: any = nil
	for _, running in (if preset > 0 then { false } else { false, true }) do
		local a = BotBrain.planAttack(view, traj, now, untilT, facing, running, false, nil, phase)
		if a and (best == nil or a.tc < best.tc) then
			best = a
		end
	end
	if not best then
		return nil
	end
	if preset > 0 then
		local cs = best.jumpAt - best.charge * Tune.get("Jump.ChargeTime")
		b.pos, b.prevPos, b.vel = best.takeoff, best.takeoff, Vector3.zero
		if cs < sim.game then
			b.chargeFrom = cs
		end
	end
	return {
		kind = "attack",
		goal = best.goal,
		goalAt = best.goalAt,
		facing = facing,
		pressKind = "Spike",
		pressAt = best.tc,
		contactAt = best.tc,
		jumpAt = best.jumpAt,
		jumpCharge = best.charge,
		running = best.running,
		runFrom = best.runFrom,
		airRelease = best.airRelease,
		stillpoint = false,
		targetSide = -b.side,
	}
end

type Scene = {
	name: string,
	place: { [number]: Vector3 },
	lead: { MatchSim.DrillLead },
	hitter: number,
	fromT: number?, -- the scripted contact's earliest time after the lead (s); nil = the hitter's own plan
	preset: number?, -- s before the lead touch the scripted hitter may start its (standing) charge
	stand: { number }, -- A bots told to stand (base at their spot) once the plan is made
	flight: number, -- the live ball's planned flight to its target (s)
}

local function setScene(sim: Sim, name: string, tempo: string, frac: number?, hitterRole: string): Scene?
	local side = sideOf("A")
	local setter = byRole(sim, "A", "setter")
	local mid = frontOf(sim, "A", "middle") :: Bot
	local contact = Vector3.new(side * 6, SET_Y, -side * 4)
	-- the far pin: the side of the net away from the setter target
	local pinZ = side * (Court.halfWidth() - 4)
	local point = Vector3.new(side * Config.Bot.Formations.PinNetDistance, BotBrain.fullHitY(), pinZ)
	local flight = TouchMath.setTempoTime(tempo)
	local g, k = BallSim.feelFor("Set")
	local v0 = BallSim.solveLaunch(contact, point, flight, g, k)
	local traj = Trajectory.new(contact, v0, 0, nil, g, k)
	local place: { [number]: Vector3 } = { [setter.id] = Vector3.new(contact.X, STAND, contact.Z) }
	-- the middle starts on the set's path: under the ball at F of the flight, 6 studs back from its hitting root
	-- (room for a run-up); with no F, 3 studs off the net behind the setter target's lane
	if frac then
		local p = Trajectory.positionAt(traj, frac * flight)
		place[mid.id] = Vector3.new(p.X + side * Config.Spike.HandForward, STAND, p.Z)
	else
		place[mid.id] = Vector3.new(side * 9, STAND, -side * 1)
	end
	local hitter = mid.id
	local stand = { setter.id }
	if hitterRole == "pin" then
		-- the pin hitter: A's front-row player nearest the pin point (not the middle)
		local best, bd = nil :: Bot?, math.huge
		for _, b in sim.bots do
			local pos = BotTeam.courtPosition(b.slot, 1, 6)
			if b.team == "A" and BotTeam.isFront(pos) and b.role ~= "middle" and b.role ~= "setter" then
				local d = math.abs(b.pos.Z - pinZ)
				if d < bd then
					best, bd = b, d
				end
			end
		end
		hitter = (best :: Bot).id
		place[hitter] = Vector3.new(side * 16, STAND, pinZ)
	end
	for _, b in sim.bots do
		local pos = BotTeam.courtPosition(b.slot, 1, 6)
		if b.team == "A" and b.id ~= hitter and b.id ~= setter.id and BotTeam.isFront(pos) then
			table.insert(stand, b.id)
		end
	end
	local passer = byRole(sim, "A", "opposite")
	local passFrom = Vector3.new(side * 40, PASS_Y, 0)
	local gp, kp = BallSim.feelFor("Receive")
	local pv0 = BallSim.solveLaunch(passFrom, contact, 1.3, gp, kp)
	place[passer.id] = Vector3.new(passFrom.X, STAND, passFrom.Z)
	return {
		name = name,
		place = place,
		lead = {
			{
				bot = passer.id,
				kind = "Receive",
				rule = "Receive",
				contact = passFrom,
				v0 = pv0,
				feel = "Receive",
			},
			{ bot = setter.id, kind = "Set", rule = "Set", contact = contact, v0 = v0, feel = "Set" },
		},
		hitter = hitter,
		fromT = if frac then frac * flight else nil,
		preset = if frac then 0.6 else nil,
		stand = stand,
		flight = flight,
	}
end

local function quickScene(sim: Sim): Scene
	local side = sideOf("A")
	local setter = byRole(sim, "A", "setter")
	local mid = frontOf(sim, "A", "middle") :: Bot
	local contact = Vector3.new(side * 6, SET_Y, -side * 4)
	local point = Vector3.new(side * Config.Bot.Formations.MiddleNetDistance, BotBrain.fullHitY(), -side * 0)
	local flight = TouchMath.setTempoTime("Quick")
	local g, k = BallSim.feelFor("Set")
	local v0 = BallSim.solveLaunch(contact, point, flight, g, k)
	local passer = byRole(sim, "A", "opposite")
	local passFrom = Vector3.new(side * 40, PASS_Y, 0)
	local gp, kp = BallSim.feelFor("Receive")
	local pv0 = BallSim.solveLaunch(passFrom, contact, 1.3, gp, kp)
	local stand = { setter.id }
	for _, b in sim.bots do
		local pos = BotTeam.courtPosition(b.slot, 1, 6)
		if b.team == "A" and b.id ~= mid.id and b.id ~= setter.id and BotTeam.isFront(pos) then
			table.insert(stand, b.id)
		end
	end
	return {
		name = "quick",
		place = {
			[setter.id] = Vector3.new(contact.X, STAND, contact.Z),
			[mid.id] = Vector3.new(side * 12, STAND, -side * 1),
			[passer.id] = Vector3.new(passFrom.X, STAND, passFrom.Z),
		},
		lead = {
			{
				bot = passer.id,
				kind = "Receive",
				rule = "Receive",
				contact = passFrom,
				v0 = pv0,
				feel = "Receive",
			},
			{ bot = setter.id, kind = "Set", rule = "Set", contact = contact, v0 = v0, feel = "Set" },
		},
		hitter = mid.id,
		fromT = 0,
		preset = 0,
		stand = stand,
		flight = flight,
	}
end

-- A tight pass: from deep to 2 studs off the net at the pass's top, high enough to hit.
local function apeScene(sim: Sim, frac: number): Scene
	local side = sideOf("A")
	local setter = byRole(sim, "A", "setter")
	local mid = frontOf(sim, "A", "middle") :: Bot
	local passer = byRole(sim, "A", "opposite")
	local passFrom = Vector3.new(side * 40, PASS_Y, side * 6)
	local target = Vector3.new(side * 3, SET_Y, -side * 2)
	local flight = 1.3
	local g, k = BallSim.feelFor("Receive")
	local v0 = BallSim.solveLaunch(passFrom, target, flight, g, k)
	local stand = { setter.id }
	for _, b in sim.bots do
		local pos = BotTeam.courtPosition(b.slot, 1, 6)
		if b.team == "A" and b.id ~= mid.id and b.id ~= setter.id and BotTeam.isFront(pos) then
			table.insert(stand, b.id)
		end
	end
	return {
		name = `ape{math.floor(frac * 10 + 0.5)}`,
		place = {
			[setter.id] = Vector3.new(side * 10, STAND, side * 10),
			[mid.id] = Vector3.new(side * 10, STAND, -side * 2),
			[passer.id] = Vector3.new(passFrom.X, STAND, passFrom.Z),
		},
		lead = {
			{
				bot = passer.id,
				kind = "Receive",
				rule = "Receive",
				contact = passFrom,
				v0 = v0,
				feel = "Receive",
			},
		},
		hitter = mid.id,
		fromT = frac * flight,
		stand = stand,
		flight = flight,
	}
end

type BlockerRow = {
	id: number,
	taskAt: number?, -- first frame with a block task
	plannedJump: number?, -- that task's jumpAt
	lastPlannedJump: number?,
	tookOff: number?,
	yAtContact: number?,
	vyAtContact: number?,
	apexIn: number?, -- s from the contact to its apex (> 0 = still rising)
}

local function fmt(x: number?): string
	return if x == nil then "-" else string.format("%.3f", x)
end

local function run(build: (sim: Sim) -> Scene?): { [string]: any }?
	local sim = MatchSim.new({
		fps = FPS,
		teamSize = 6,
		seed = SEED,
		crn = true,
		stillpointChance = 0,
		record = true,
	})
	local scene = build(sim)
	if not scene then
		return nil
	end
	local t0 = 0
	local out: { [string]: any } = { name = scene.name, reads = {}, rereads = {}, blockers = {} }
	local blockers: { [number]: BlockerRow } = {}
	local hitter = sim.byId[scene.hitter]
	local forced = false
	local contactAt: number? = nil
	local spikeTraj: Trajectory.Trajectory? = nil
	local after: string? = nil
	hooks.reread = function(w: any, team: string, bp: any)
		if team == "B" and contactAt == nil then
			table.insert(out.rereads, {
				t = w.now - t0,
				cross = if bp then bp.crossAt - t0 else nil,
				jump = if bp then bp.jumpAt - t0 else nil,
			})
		end
	end
	hooks.takeoff = function(w: any, team: string, h: any)
		if team == "B" and h and out.seenAir == nil then
			out.seenAir = w.now - t0
			out.seenAirId = h.id
		end
	end
	hooks.commit = function(w: any, team: string, h: any)
		if team == "B" and out.commitAt == nil then
			out.commitAt = w.now - t0
			out.commitHitter = h.id
		end
	end
	hooks.assign = function(w: any, team: string)
		if team == "B" and w.kind == "Set" and contactAt == nil then
			local pa = BotBrain.predictedAttack(w, team, BotBrain.planEnd(w.plan))
			table.insert(out.reads, {
				t = w.now - t0,
				tc = if pa then pa.tc - t0 else nil,
				hitter = if pa then pa.hitter.id else nil,
				kind = if pa then pa.kind else nil,
			})
		elseif team == "B" and contactAt == nil then
			table.insert(out.reads, { t = w.now - t0, note = `no block plan on a {w.kind}` })
		end
	end
	local readsSeen = 0
	local function stop(s: Sim): boolean
		-- the defence's plan reads (blockplan events)
		local evs = s.events :: { any }
		for i = readsSeen + 1, #evs do
			local e = evs[i]
			local ok, d = pcall(function(): any
				return MatchLog.decode(e)
			end)
			if ok and type(d) == "table" and d.ev == "blockplan" and d.team == "B" and contactAt == nil then
				out.went = d.went
			end
		end
		readsSeen = #evs
		if not forced then
			forced = true
			t0 = (s.ball :: any).traj.t0
			for _, id in scene.stand do
				local b = s.byId[id]
				b.task = { kind = "base", goal = b.pos, goalAt = s.game, facing = b.facing }
			end
			if scene.fromT then
				local ball = s.ball :: any
				local untilT = BotBrain.planEnd(ball.plan)
				local task = forcedAttack(s, hitter, ball.traj, t0 + scene.fromT, untilT, scene.preset or 0)
				if not task then
					out.noPlan = true
					return true
				end
				hitter.task = task
				out.plannedContact = (task.contactAt :: number) - t0
			else
				local task = hitter.task
				out.plannedContact = if task and task.contactAt then task.contactAt - t0 else nil
			end
			out.planned = hitter.task and hitter.task.kind
			out.ballAtPlanned = if out.plannedContact
				then Trajectory.positionAt((s.ball :: any).traj, t0 + out.plannedContact)
				else nil
		end
		-- keep the stand orders and the scripted attack through the attacking team's replans
		for _, b in s.bots do
			if b.team == "B" and contactAt == nil then
				local row = blockers[b.id]
				local task = b.task
				if task and task.kind == "block" then
					if not row then
						row = { id = b.id, taskAt = s.game - t0, plannedJump = (task.jumpAt or 0) - t0 }
						blockers[b.id] = row
					end
					if b.air == nil then
						row.lastPlannedJump = (task.jumpAt or 0) - t0
					end
				end
				if row and b.air and b.air.block and row.tookOff == nil then
					row.tookOff = b.air.t0 - t0
				end
			end
		end
		if hitter.air and out.hitterTakeoff == nil then
			out.hitterTakeoff = hitter.air.t0 - t0
		end
		local ball = s.ball :: any
		if ball and contactAt == nil and ball.kind == "Spike" and ball.toucher == hitter.id then
			contactAt = ball.traj.t0
			spikeTraj = ball.traj
			out.contact = ball.traj.t0 - t0
			out.contactY = ball.traj.p0.Y
			for _, row in blockers do
				local b = s.byId[row.id]
				if b.air and b.air.block then
					local tau = (contactAt :: number) - b.air.t0
					row.yAtContact = b.pos.Y
					row.apexIn = BotBrain.apexTime(b.air.vy0) - tau
				end
			end
			-- the digger nearest the unblocked landing
			local _, land = Trajectory.landing(ball.traj, BallSim.floorContactY())
			out.landing = land
			local nd, nid, nkind = math.huge, nil, nil
			for _, b in s.bots do
				if b.team == "B" and not (b.task and b.task.kind == "block") then
					local d = Vector3.new(b.pos.X - land.X, 0, b.pos.Z - land.Z).Magnitude
					if d < nd then
						nd, nid, nkind =
							d, b.id, if b.task then b.task.kind .. "/" .. tostring(b.task.defence) else "-"
					end
				end
			end
			out.digger, out.diggerD, out.diggerTask = nid, nd, nkind
		end
		if contactAt and after == nil and ball and ball.traj ~= spikeTraj then
			after = `{ball.kind} by {ball.toucher}`
			out.after = after
		end
		-- the attack's first answer is known (or 3 s past the contact): the scene ends
		return after ~= nil or (contactAt ~= nil and s.game > contactAt + 3) or s.game - t0 > 6
	end
	local winner = MatchSim.drill(sim, {
		key = SEED,
		serving = "B",
		rotation = { A = 1, B = 1 },
		place = scene.place,
		lead = scene.lead,
		stop = stop,
	})
	out.winner = winner
	out.after = out.after or (if contactAt then "landed / ended" else "no spike")
	out.flight = scene.flight
	for _, row in blockers do
		table.insert(out.blockers, row)
	end
	table.sort(out.blockers, function(a, b)
		return a.id < b.id
	end)
	return out
end

local list: { (sim: Sim) -> Scene? } = {}
for _, tempo in { "Medium", "Quick" } do
	table.insert(list, function(sim)
		return setScene(sim, `pin{tempo}`, tempo, nil, "pin")
	end)
	for _, f in (if tempo == "Medium" then { 0.3, 0.5, 0.7 } else { 0.5, 0.7, 0.9 }) do
		table.insert(list, function(sim)
			return setScene(sim, `mid{f}{tempo}`, tempo, f, "middle")
		end)
	end
end
table.insert(list, quickScene)
for _, f in { 0.4, 0.55, 0.7 } do
	table.insert(list, function(sim)
		return apeScene(sim, f)
	end)
end

print(
	`block_trace fps {FPS} seed {SEED} (TimeScale {Tune.get("Ball.TimeScale")}, ReadCharge {Config.Bot.ReadCharge})`
)
for _, build in list do
	local r = run(build)
	if not r then
		continue
	end
	print(
		`\n== {r.name}: flight {fmt(r.flight)} planned contact {fmt(r.plannedContact)} ({r.planned})`
			.. ` hitter takeoff {fmt(r.hitterTakeoff)} contact {fmt(r.contact)} y {fmt(r.contactY)}`
			.. (if r.noPlan then " NO PLAN" else "")
	)
	for _, rd in r.reads do
		print(
			`  plan read @{fmt(rd.t)}: readTc {fmt(rd.tc)} hitter {rd.hitter} {rd.kind or ""} {rd.note or ""}`
		)
	end
	local rr = r.rereads
	if #rr > 0 then
		print(
			`  rereads: {#rr}, first @{fmt(rr[1].t)} cross {fmt(rr[1].cross)}, last @{fmt(rr[#rr].t)} cross {fmt(
				rr[#rr].cross
			)} jump {fmt(rr[#rr].jump)}`
		)
	end
	print(
		`  seen in air @{fmt(r.seenAir)} (id {r.seenAirId}); take-off commit @{fmt(r.commitAt)} (hitter {r.commitHitter})`
	)
	for _, b in r.blockers do
		print(
			`  blocker {b.id}: task @{fmt(b.taskAt)} planned jump {fmt(b.plannedJump)} -> {fmt(
				b.lastPlannedJump
			)}, took off {fmt(b.tookOff)}, apex in {fmt(b.apexIn)} at contact`
		)
	end
	if #r.blockers == 0 then
		print("  no blocker")
	end
	print(
		`  nearest digger {r.digger} {fmt(r.diggerD)} studs ({r.diggerTask}); next: {r.after}; winner {r.winner}`
	)
end
