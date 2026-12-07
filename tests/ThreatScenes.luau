--!strict
-- T-148: the block-timing scenes (step 1's trace, step 2's rows). 6v6 MatchSim drills, team A attacks, B defends,
-- Stillpoint off, from constructed lead touches:
--   midF     a low set from A's setter target to the far pin (tempo Quick / Medium), hit by A's front-row MIDDLE at the
--            first contact its planner finds at or after F of the set's flight (F = 0.3 / 0.5 / 0.7): a scripted
--            attacker (its task is planAttack's plan at that contact; nobody else on A attacks: the other hitters and
--            the setter stand)
--   pin      the same set hit by the pin hitter at its own planned contact (the control: the set's destination)
--   quick    a Quick set to the middle's point at the net, hit by the middle at the first contact it can make
--   apeF     a tight pass (Receive) to above the net band, attacked on touch 2 by A's front-row middle (the setter stands)
--   fakeF    the ape's run-in to the same take-off spot, without the jump (a fake: nothing to block)
--   decoyF   A-151: the pin scene with A's middle standing on the set's path at F of its flight (the midF spot) and never
--            attacking (a fake quick): the pin hitter hits the set at its own planned contact
-- ThreatScenes.run(build, fps, seed, hooks?) plays one scene and returns its trace (tools/block_trace prints it);
-- `hooks` (optional) gets the scene's reread / takeoff / commit / assign callbacks for a caller that wraps those reads.
-- ThreatScenes.list = { name, build } in the trace order.
local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotDriver = require("../src/shared/BotDriver")
local BotLimits = require("../src/shared/BotLimits")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")
local Tune = require("../src/shared/Tune")

local ThreatScenes = {}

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
	fake: boolean?, -- T-148: the scripted hitter runs to its take-off spot and never jumps (a fake)
	flight: number, -- the live ball's planned flight to its target (s)
}

local function setScene(
	sim: Sim,
	name: string,
	tempo: string,
	frac: number?,
	hitterRole: string,
	decoy: number? -- A-151: with hitterRole "pin", the middle stands at the midF spot for F = decoy
): Scene?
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
	local at = frac or decoy
	if at then
		local p = Trajectory.positionAt(traj, at * flight)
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

-- `start` (optional): the middle's start as (X, Z) in team A's own frame (default (12, 1), the scene as built for
-- T-148; T-234's live twin starts it elsewhere, ThreatScenes.quickFrom)
local function quickScene(sim: Sim, start: { number }?): Scene
	local sx, sz = 12, 1
	if start then
		sx, sz = start[1], start[2]
	end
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
		name = if start then `quick@{sx},{sz}` else "quick",
		place = {
			[setter.id] = Vector3.new(contact.X, STAND, contact.Z),
			[mid.id] = Vector3.new(side * sx, STAND, -side * sz),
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
local function apeScene(sim: Sim, frac: number, fake: boolean?): Scene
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
		name = `{if fake then "fake" else "ape"}{math.floor(frac * 10 + 0.5)}`,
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
		fake = fake,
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
	-- A-147: the box centre's Z gap to the spike's net crossing at the crossing time (the arc as steered on the last
	-- frame up to the crossing: where the box is when the ball gets there)
	crossGap: number?,
	-- A-147: the box centre's Z gap to the read crossing (the last main block task's blockCross before the contact)
	-- at the read's crossing time, on the arc as steered at the contact
	readGap: number?,
	crossTop: number?, -- A-151: the box top (Y) at the spike's net crossing, on the arc as steered (as crossGap)
	quick: boolean?, -- A-151: it held a commit block on the quick (task.defence "quick") before the contact
	chargeFrom: number?, -- A-151: when its first jump charge started
}

function ThreatScenes.run(
	build: (sim: Sim) -> Scene?,
	fps: number,
	seed: number,
	hooks: { [string]: any }?
): { [string]: any }?
	local hk: { [string]: any } = hooks or {}
	local sim = MatchSim.new({
		fps = fps,
		teamSize = 6,
		seed = seed,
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
	hk.reread = function(w: any, team: string, bp: any)
		if team == "B" and contactAt == nil then
			table.insert(out.rereads, {
				t = w.now - t0,
				cross = if bp then bp.crossAt - t0 else nil,
				jump = if bp then bp.jumpAt - t0 else nil,
			})
		end
	end
	hk.takeoff = function(w: any, team: string, h: any)
		if team == "B" and h and out.seenAir == nil then
			out.seenAir = w.now - t0
			out.seenAirId = h.id
		end
	end
	hk.commit = function(w: any, team: string, h: any)
		if team == "B" and out.commitAt == nil then
			out.commitAt = w.now - t0
			out.commitHitter = h.id
		end
	end
	hk.assign = function(w: any, team: string)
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
				if scene.fake then
					task = { kind = "base", goal = task.goal, goalAt = task.goalAt, facing = task.facing }
				end
				hitter.task = task
				out.plannedContact = if scene.fake then nil else (task.contactAt :: number) - t0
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
					if task.defence == "quick" then
						row.quick = true
					end
					-- A-147: the read crossing (the main block task's glide target; the take-off read's once it re-planned)
					if task.blockCross and task.crossAt then
						out.readCrossZ = task.blockCross.Z
						out.readCrossT = task.crossAt
					end
				end
				if row and b.chargeFrom and row.chargeFrom == nil then
					row.chargeFrom = b.chargeFrom - t0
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
			local tX = Trajectory.planeCrossTime(ball.traj, "X", 0)
			if tX then
				out.crossT = tX
				out.crossZ = Trajectory.positionAt(ball.traj, tX).Z
				out.crossY = Trajectory.positionAt(ball.traj, tX).Y
			end
			for _, row in blockers do
				local b = s.byId[row.id]
				if b.air and b.air.block and out.readCrossZ then
					local root = BotDriver.airRoot(b.air, out.readCrossT - b.air.t0)
					row.readGap = math.abs(BotBrain.blockCentre(root, sideOf("B")).Z - out.readCrossZ)
				end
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
		-- A-147: each airborne blocker's box at the spike's net crossing, on every frame up to it
		if spikeTraj and out.crossT and s.game <= out.crossT + 1e-9 then
			for _, row in blockers do
				local b = s.byId[row.id]
				if b.air and b.air.block then
					local root = BotDriver.airRoot(b.air, out.crossT - b.air.t0)
					local c = BotBrain.blockCentre(root, sideOf("B"))
					row.crossGap = math.abs(c.Z - out.crossZ)
					row.crossTop = root.Y + Tune.get("Block.BoxUp") + Tune.get("Block.Height") / 2
				end
			end
		end
		if contactAt and after == nil and ball and ball.traj ~= spikeTraj then
			after = `{ball.kind} by {ball.toucher}`
			out.after = after
		end
		-- the attack's first answer is known (or 3 s past the contact): the scene ends
		return after ~= nil or (contactAt ~= nil and s.game > contactAt + 3) or s.game - t0 > 6
	end
	local winner = MatchSim.drill(sim, {
		key = seed,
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

-- name -> builder, in the trace order
ThreatScenes.list = {} :: { { name: string, build: (sim: Sim) -> Scene? } }
local list = ThreatScenes.list
for _, tempo in { "Medium", "Quick" } do
	table.insert(list, {
		name = `pin{tempo}`,
		build = function(sim)
			return setScene(sim, `pin{tempo}`, tempo, nil, "pin")
		end,
	})
	for _, f in (if tempo == "Medium" then { 0.3, 0.5, 0.7 } else { 0.5, 0.7, 0.9 }) do
		table.insert(list, {
			name = `mid{f}{tempo}`,
			build = function(sim)
				return setScene(sim, `mid{f}{tempo}`, tempo, f, "middle")
			end,
		})
	end
end
table.insert(list, {
	name = "quick",
	build = function(sim)
		return quickScene(sim)
	end,
})
for _, f in { 0.4, 0.55, 0.7 } do
	table.insert(list, {
		name = `ape{math.floor(f * 10 + 0.5)}`,
		build = function(sim)
			return apeScene(sim, f)
		end,
	})
end
for _, f in { 0.3, 0.5, 0.7 } do
	table.insert(list, {
		name = `decoy{f}Medium`,
		build = function(sim)
			return setScene(sim, `decoy{f}Medium`, "Medium", nil, "pin", f)
		end,
	})
end
for _, f in { 0.4, 0.55, 0.7 } do
	table.insert(list, {
		name = `fake{math.floor(f * 10 + 0.5)}`,
		build = function(sim)
			return apeScene(sim, f, true)
		end,
	})
end

-- T-234 re-pin pass: scenes outside the list (the list's rows and counts stay as they are), for live twins and scans.
-- The quick scene with the middle starting at (x, z) in team A's frame (the list's "quick" = (12, 1)).
function ThreatScenes.quickFrom(x: number, z: number): (sim: Sim) -> Scene?
	return function(sim)
		return quickScene(sim, { x, z })
	end
end

-- The decoy scene (A's middle standing on the set's path at `f` of its flight, the pin hitter hits) for any tempo
-- (the list's decoyF = decoy(F, "Medium")).
function ThreatScenes.decoy(f: number, tempo: string): (sim: Sim) -> Scene?
	return function(sim)
		return setScene(sim, `decoy{f}{tempo}`, tempo, nil, "pin", f)
	end
end

return ThreatScenes
