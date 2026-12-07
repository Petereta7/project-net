--!strict
-- T-108 part 3b: drills. Short seeded 6v6 scenarios started from a constructed state instead of a whole match, so a
-- tuning run spends its simulated seconds on the situations it is tuning (TASKS T-108 item 2).
--
-- A drill = a start state (MatchSim.DrillStart: the rally reset for the team that served, both teams' rotations, bots at
-- their start spots, lead touches committed through the sim's own server, optionally a forced attack target) + an end
-- rule (the point, or the outcome below being known) + a score. Everything after the start is the normal sim: the bots
-- set, plan, move, jump, block and dig on their own; only the forced attack's landing spot is the drill's.
--
-- Library v1 (Drills.LIBRARY). Team A attacks by default, team B defends (Drills.build's `attacking` flips it):
--   pinLine     a good pass to the setter in a pin rotation (Drills.PIN_ROTATIONS); the first attack, if from |Z| >=
--               Drills.SIDE_Z (A-225: the swap's outside at |Z| 3-8 today, or a pin), is forced to the line CLASS (a
--               quick inside SIDE_Z = void). The names keep "pin" (CRN keys); the classes are by landing. A-087: the hitter picks the cell itself, the
--               first of its own BotBrain.targets ranking whose path Drills.shotOf calls pinLine (the same covered-path
--               skip). No open line cell = classDenied: the hitter keeps its own aim and the drill plays on and scores
--               (the defence took the line away; voiding it would drop exactly the runs it defended well).
--               A-090 item 2: the guarded drills (pinLine / pinCross / deepCorner) start from a REAL SERVE: no lead
--               pass; the defending team serves with the normal serve model (MatchSim.drill's start.serve) and the
--               attacking team's bots receive it themselves, so the defence's positions at the attack come from the
--               game's own rally flow (server deep and walking in, front row leaving its serve spots). A pass under
--               PASS_MIN (or an ace / serve error) = void, stopped there.
--   pinCross    the same, the cross-court class (the angle)
--   tip         a feint forced over the block toward the line side (a fixed target)
--   receive     a serve forced into one of the receiving team's 6 zones, float or jump (Spec.serve / Spec.zone)
--   outOfSystem a pass 10-16 studs off the setter's target, nothing forced: the bots choose the set and the attack
--   deepCorner  the pin attack forced to the cross deep corner class
--   pinLineCell / pinCrossCell / deepCornerCell  part 3b's forced CELL drills: the attack lands at a drawn point in the
--               class's box whatever the defence does ("the defence's worst case"), so no realism guard
-- Realism guard (A-087, tests/DrillRealism): pinLine / pinCross / deepCorner are guarded (Drills.GUARDED): tools/bot_tune
-- uses them only with a cached "pass" verdict. tip and the *Cell drills are unguarded (Drills.UNGUARDED, with the reason):
-- a run file must list them in "unguarded".
-- The blockers are whoever the defence sends up (the drill doesn't force "1 blocker"). No Stillpoint in drills
-- (Drills.run's stillpointChance 0): its pick would replace the forced attack.
--
-- Outcomes. Attack drills (and the full-match situations of the realism guard, the same classifier):
--   kill     the attacking team wins the point off its attack (a block touch that goes out = a tool = a kill)
--   blocked  a block touch on the attack, and the defence wins it or play goes on (a stuff, a soft or covered block)
--   dug      the defence's first touch is a dig (Receive / Dive / Set) on the attack
--   error    the attacking team loses the point without a block or dig (out, net, antenna, a touch fault)
--   free     the ball crossed (or scored) off a non-attack touch (a free ball / overpass)
--   void     a forced-attack drill whose attack wasn't its situation (a middle attack in a pin drill, a target out of
--            reach, or no attack at all): not scored (score NaN); callers drop it
-- Receive drills: ace (the serving team wins before a receive), serve_error, pass (quality 0..1: Drills.passQuality).
--
-- The builders are pure: (name, seed, index) -> the same spec. The fixture heights / flight times are the 6v6 sim's
-- own (measured on seed 3: pass contact 5.4-5.8, set contact 6.0, pass flight ~1.28 s, float serve contact 5.25,
-- jump serve contact ~16 at ~8 studs inside the baseline).

local BallSim = require("../src/shared/BallSim")
local BotBrain = require("../src/shared/BotBrain")
local BotTeam = require("../src/shared/BotTeam")
local Config = require("../src/shared/Config")
local Court = require("../src/shared/Court")
local MatchLog = require("../src/shared/MatchLog")
local MatchSim = require("./MatchSim")
local TouchMath = require("../src/shared/TouchMath")
local Trajectory = require("../src/shared/Trajectory")

local Drills = {}

-- (the *Cell names go last, so the part 3b drills keep their builder streams / CRN keys)
Drills.LIBRARY = {
	"pinLine",
	"pinCross",
	"tip",
	"receive",
	"outOfSystem",
	"deepCorner",
	"pinLineCell",
	"pinCrossCell",
	"deepCornerCell",
}
Drills.ATTACK_SHOTS = {
	pinLine = true,
	pinCross = true,
	tip = true,
	deepCorner = true,
	pinLineCell = true,
	pinCrossCell = true,
	deepCornerCell = true,
}
-- The shot class each attack drill is built to be (Drills.shotOf's names).
Drills.CLASS_OF = {
	pinLine = "pinLine",
	pinCross = "pinCross",
	tip = "tip",
	deepCorner = "deepCorner",
	pinLineCell = "pinLine",
	pinCrossCell = "pinCross",
	deepCornerCell = "deepCorner",
}
-- A-087: the class-forced drills (forced = the hitter's own pick inside the class) that carry a realism guard.
Drills.GUARDED = { "pinLine", "pinCross", "deepCorner" }
-- Attack drills without a realism guard, and why (a run file must list them in "unguarded").
Drills.UNGUARDED = {
	tip = "bots never feint in full matches yet (no situations to compare; T-101's shot variety)",
	pinLineCell = "a forced cell, not the match situation (the defence's worst case)",
	pinCrossCell = "a forced cell, not the match situation (the defence's worst case)",
	deepCornerCell = "a forced cell, not the match situation (the defence's worst case)",
}
Drills.OUTCOMES = { "kill", "blocked", "dug", "error", "free", "ace", "serve_error", "pass", "void" }

local STAND = BotBrain.STANDING_Y
local PASS_CONTACT_Y = 5.6
local SET_CONTACT_Y = 6.0
local PASS_FLIGHT = { 1.15, 1.4 }
local FLOAT_CONTACT_Y = 5.25
local JUMP_CONTACT_Y = 16
local JUMP_INSIDE = 8 -- studs inside the baseline at a jump serve's contact
local JUMP_POWERS = { 1, 0.85, 0.7, 0.55, 0.45 }
Drills.PASS_SCALE = 20 -- studs off the setter's target at which a pass's quality reaches 0
Drills.PASS_MIN = 0.85 -- A-090: a good pass (the realism filter's, and a served drill's void line)

export type Spec = {
	name: string,
	seed: number,
	index: number,
	attacking: string, -- the team with the ball after the lead touches (receive drills: the receiving team)
	start: MatchSim.DrillStart, -- without `stop` (Drills.run adds the drill's end rule)
	shot: string?, -- attack drills: the shot class the forced attack is built to be (Drills.shotOf)
	serve: string?, -- receive drills: "float" / "jump"
	zone: number?, -- receive drills: 1..6
	served: boolean?, -- A-090 item 2: the start is a real serve by the defending team (start.serve), not a lead pass
}

export type Result = {
	outcome: string,
	score: number,
	quality: number?, -- receive drills
	forced: boolean?, -- attack drills with a forced attack: false = out of reach, the bot's own aim was used
	classDenied: boolean?, -- class drills: no open cell of the class at the contact; played on with the bot's own aim
	shot: string?, -- the attack's measured shot class (attack drills)
	winner: string?, -- nil = stopped by the end rule before a point
	hash: string, -- MatchLog.hash of the drill's event stream (the determinism rows)
	events: { string },
	stats: MatchSim.Stats, -- the sim's counters (T-108 part 4's disqualify rules read reject_* / missReachable)
	pass: number?, -- served drills: the attacking team's first touch (the pass) quality, Drills.passQuality
	voidWhy: string?, -- served drills: "pass" (< PASS_MIN), "no pass" (ace / serve error / no receive); nil otherwise
	defence: { number }?, -- the defenders' flat studs to their base at the attack's contact (Drills.watchDefence)
}

local function other(team: string): string
	return if team == "A" then "B" else "A"
end

local function sideOf(team: string): number
	return BotBrain.sideSign(team)
end

-- The drill's own builder rng: (seed, drill, index) -> a stream no sim draw touches.
local function nameIndex(name: string): number
	for i, n in Drills.LIBRARY do
		if n == name then
			return i
		end
	end
	return #Drills.LIBRARY + 1 -- generated drills (from a heat map)
end

local function builderRng(seed: number, name: string, index: number): BotBrain.Rng
	return BotBrain.rng(MatchSim.streamSeed(seed, index, 1000 + nameIndex(name)))
end

-- The CRN key of drill `index` of `name`: different drills and indices never share a key.
function Drills.key(name: string, index: number): number
	return nameIndex(name) * 100000 + index
end

local function u(r: BotBrain.Rng, lo: number, hi: number): number
	return BotBrain.range(r, lo, hi)
end

-- 1..n, uniform.
local function pick(r: BotBrain.Rng, n: number): number
	return math.clamp(math.floor(BotBrain.next(r) * n) + 1, 1, n)
end

-- The receiving team's rotations whose first ball the bots set to a pin (measured at 13bffb2: 8 drills each, rotations
-- 2 / 3 / 5 attacked from a pin 7-8 / 8, rotations 1 / 4 / 6 never: their outside hitters start the play across the
-- court from their pin). Pin drills draw from these; the others use all six.
Drills.PIN_ROTATIONS = { 2, 3, 5 }

-- The 6v6 members of `team` in rotation `rot` (lineup slot `rot` in court position 1, MatchSim's serverIdx).
local function members(team: string, rot: number): { BotTeam.Member }
	local out = {}
	for slot = 1, 6 do
		table.insert(out, {
			id = (if team == "A" then 0 else 100) + slot,
			role = BotTeam.roleFor(slot, 6),
			position = BotTeam.courtPosition(slot, rot, 6),
		})
	end
	return out
end

local function rotations(team: string, att: number, def: number): { A: number, B: number }
	return if team == "A" then { A = att, B = def } else { A = def, B = att }
end

local function setterId(team: string): number
	for _, m in members(team, 1) do
		if m.role == "setter" then
			return m.id
		end
	end
	error("no setter")
end

-- A pass from one of the receiving team's W passers (its receive spot, jittered) to `target` at set height: the passer
-- placed there, the Receive lead touch. Returns (place, lead).
local function passLead(
	r: BotBrain.Rng,
	team: string,
	rot: number,
	target: Vector3
): ({ [number]: Vector3 }, MatchSim.DrillLead)
	local side = sideOf(team)
	local spots = BotTeam.receiveSpots(side, members(team, rot))
	local passers = {}
	local setter = setterId(team)
	for _, m in members(team, rot) do
		if m.id ~= setter then
			table.insert(passers, m.id)
		end
	end
	local id = passers[pick(r, #passers)]
	local spot = spots[id] + Vector3.new(u(r, -1.5, 1.5), 0, u(r, -1.5, 1.5))
	local root = Vector3.new(spot.X, STAND, spot.Z)
	local contact = Vector3.new(spot.X, PASS_CONTACT_Y, spot.Z)
	local g, k = BallSim.feelFor("Receive")
	local v0 = BallSim.solveLaunch(contact, target, u(r, PASS_FLIGHT[1], PASS_FLIGHT[2]), g, k)
	return { [id] = root }, {
		bot = id,
		kind = "Receive",
		rule = "Receive",
		contact = contact,
		v0 = v0,
		feel = "Receive",
	}
end

-- The setter's target at set height, jittered by up to `jitter` studs.
local function setterBall(r: BotBrain.Rng, team: string, jitter: number): Vector3
	local p = BotTeam.setterTarget(sideOf(team))
	return Vector3.new(p.X + u(r, -jitter, jitter), SET_CONTACT_Y, p.Z + u(r, -jitter, jitter))
end

-- The landing target of shot class `shot` for an attack by `team` from a pin whose Z sign is `zs` (on the court
-- across), at the drill's pre-drawn spots `ux`, `uz` (0..1) inside the class's box.
local SHOT_BOX = { -- depth from the net (x), |Z| (z), and the Z sign vs the pin (same = down the line)
	pinLine = { x = { 24, 40 }, z = { 22, 27 }, same = true },
	pinCross = { x = { 18, 34 }, z = { 12, 24 }, same = false },
	deepCorner = { x = { 50, 57 }, z = { 22, 27 }, same = false },
	tip = { x = { 4, 9 }, z = { 10, 20 }, same = true },
}
function Drills.shotTarget(shot: string, team: string, zs: number, ux: number, uz: number): Vector3
	local box = SHOT_BOX[shot]
	assert(box, `Drills: unknown shot {shot}`)
	local x = box.x[1] + (box.x[2] - box.x[1]) * ux
	local z = (box.z[1] + (box.z[2] - box.z[1]) * uz) * (if box.same then zs else -zs)
	return Vector3.new(-sideOf(team) * x, BallSim.floorContactY(), z)
end

-- Is `contact` a pin attack (|Z| >= Bot.SealPinZ, T-090 part 9d's pin rule)? (Drills.pinOf / the heatmap labels)
function Drills.isPin(contact: Vector3): boolean
	return math.abs(contact.Z) >= Config.Bot.SealPinZ
end

-- A-225 (Q-173): the attack drills' situation and the shot classes start at |Z| >= SIDE_Z, not at the pins. On today's
-- Config the first ball is the swap: the outside runs into the middle set and hits from |Z| 3-8 (seeds 8500-8503 x 12
-- rallies: 47 of 48 first-ball attacks at |Z| 3-8, one at 1; 0 of 118 from a pin on 8500-8509, T-233), so a pin-only
-- gate voided every guarded drill. A contact inside SIDE_Z (a quick over the setter) has no line / cross class.
Drills.SIDE_Z = 3
function Drills.isSide(contact: Vector3): boolean
	return math.abs(contact.Z) >= Drills.SIDE_Z
end

export type AttackParams = {
	name: string,
	seed: number,
	index: number,
	attacking: string,
	targetFor: (contact: Vector3) -> Vector3?, -- nil = not this drill's situation (void)
	feint: boolean?,
	shot: string?,
	rotation: number?, -- the attacking team's (lineup slot in position 1; default 1)
	defRotation: number?, -- the defending team's (default 1)
	served: boolean?, -- A-090 item 2: the defending team serves (the normal serve model) instead of a lead pass
	r: BotBrain.Rng,
}

-- An attack drill: a pass to the setter (the bots set it themselves), the team's first attack forced at
-- targetFor(contact). `served`: no constructed pass; the defending team serves and the attacking team's bots receive
-- it themselves (Drills.run voids a pass under PASS_MIN).
function Drills.attack(p: AttackParams): Spec
	local team = p.attacking
	local rot = p.rotation or 1
	if p.served then
		return {
			name = p.name,
			seed = p.seed,
			index = p.index,
			attacking = team,
			shot = p.shot,
			served = true,
			start = {
				key = Drills.key(p.name, p.index),
				serving = other(team),
				rotation = rotations(team, rot, p.defRotation or 1),
				lead = {},
				serve = true,
				attack = { team = team, targetFor = p.targetFor, feint = p.feint },
			},
		}
	end
	local place, lead = passLead(p.r, team, rot, setterBall(p.r, team, 1.5))
	return {
		name = p.name,
		seed = p.seed,
		index = p.index,
		attacking = team,
		shot = p.shot,
		start = {
			key = Drills.key(p.name, p.index),
			serving = other(team),
			rotation = rotations(team, rot, p.defRotation or 1),
			place = place,
			lead = { lead },
			attack = { team = team, targetFor = p.targetFor, feint = p.feint },
		},
	}
end

-- Receive zone `zone` (1..6) of `team`'s court: back row (1, 6, 5) deep, front row (2, 3, 4) short; 1 / 2 on the
-- defenders' right, 6 / 3 centre, 5 / 4 left (the usual numbering, as the receivers face the net).
function Drills.zoneCentre(team: string, zone: number): Vector3
	assert(zone >= 1 and zone <= 6 and zone % 1 == 0, `Drills: zone {zone}`)
	local back = zone == 1 or zone == 6 or zone == 5
	local lateral = if zone == 1 or zone == 2 then 20 elseif zone == 6 or zone == 3 then 0 else -20
	local p = BotTeam.spot(sideOf(team), if back then 45 else 15, lateral)
	return Vector3.new(p.X, BallSim.floorContactY(), p.Z)
end

-- A serve drill: `serving`'s rotation-1 server behind its baseline, the serve forced into `zone` of the other court.
local function receiveDrill(seed: number, index: number, r: BotBrain.Rng, receiving: string): Spec
	local serving = other(receiving)
	local sSide = sideOf(serving)
	local zone = (index - 1) % 6 + 1
	local serve = if (math.floor((index - 1) / 6)) % 2 == 0 then "float" else "jump"
	local rot, srvRot = pick(r, 6), pick(r, 6)
	local server = (if serving == "A" then 0 else 100) + srvRot -- the serving team's last server serves again
	local z = u(r, -20, 20)
	local centre = Drills.zoneCentre(receiving, zone)
	local lead: MatchSim.DrillLead? = nil
	local root: Vector3
	for _ = 1, 20 do
		local target = centre + Vector3.new(u(r, -4, 4), 0, u(r, -4, 4))
		if serve == "float" then
			root = Vector3.new(sSide * (Court.halfLength() + Config.Serve.BaselineGap), STAND, z)
			local contact = Vector3.new(root.X, FLOAT_CONTACT_Y, z)
			local g, k = BallSim.feelFor("Serve")
			local flight = TouchMath.serveFlightTime(contact, target, g, k)
			lead = {
				bot = server,
				kind = "Serve",
				rule = "Serve",
				contact = contact,
				v0 = BallSim.solveLaunch(contact, target, flight, g, k),
				feel = "Serve",
			}
		else
			root = Vector3.new(sSide * (Court.halfLength() - JUMP_INSIDE), STAND, z)
			local contact = Vector3.new(root.X, JUMP_CONTACT_Y, z)
			-- full power first; a short zone needs a softer hit (down to Spike.MinSpeed / MaxSpeed)
			for _, power in JUMP_POWERS do
				local path = TouchMath.buildSpikeTo(contact, target, power, sSide)
				if path then
					lead = {
						bot = server,
						kind = "Spike",
						rule = "Serve",
						contact = contact,
						v0 = path.v0,
						feel = "Spike",
					}
					break
				end
			end
		end
		if lead then
			break
		end
	end
	assert(lead, `Drills: no {serve} serve reaches zone {zone}`)
	return {
		name = "receive",
		seed = seed,
		index = index,
		attacking = receiving,
		serve = serve,
		zone = zone,
		start = {
			key = Drills.key("receive", index),
			serving = serving,
			rotation = rotations(receiving, rot, srvRot),
			place = { [server] = root :: Vector3 },
			lead = { lead :: MatchSim.DrillLead },
		},
	}
end

-- An out-of-system pass: 10-16 studs off the setter's target, away from the net, kept on our court; nothing forced.
local function outOfSystem(seed: number, index: number, r: BotBrain.Rng, team: string): Spec
	local side = sideOf(team)
	local base = setterBall(r, team, 0)
	local d = u(r, 10, 16)
	local a = u(r, -math.pi / 2, math.pi / 2) -- 0 = straight back from the net
	local dx, dz = math.cos(a) * d, math.sin(a) * d
	local x = math.clamp(base.X + side * dx, -Court.halfLength() + 3, Court.halfLength() - 3)
	local hw = Court.halfWidth() - 3
	local target = Vector3.new(x, SET_CONTACT_Y, math.clamp(base.Z + dz, -hw, hw))
	local rot, defRot = pick(r, 6), pick(r, 6)
	local place, lead = passLead(r, team, rot, target)
	return {
		name = "outOfSystem",
		seed = seed,
		index = index,
		attacking = team,
		start = {
			key = Drills.key("outOfSystem", index),
			serving = other(team),
			rotation = rotations(team, rot, defRot),
			place = place,
			lead = { lead },
		},
	}
end

-- Library drill `name`, instance `index` (1-based) of run seed `seed`. Pure: the same three give the same spec.
function Drills.build(name: string, seed: number, index: number, attacking: string?): Spec
	local team = attacking or "A"
	assert(team == "A" or team == "B", "Drills: attacking must be A / B")
	local r = builderRng(seed, name, index)
	if name == "receive" then
		return receiveDrill(seed, index, r, team)
	elseif name == "outOfSystem" then
		return outOfSystem(seed, index, r, team)
	end
	assert(Drills.ATTACK_SHOTS[name], `Drills: unknown drill {name}`)
	local shot = Drills.CLASS_OF[name]
	local ux, uz = BotBrain.next(r), BotBrain.next(r)
	local rot = Drills.PIN_ROTATIONS[pick(r, #Drills.PIN_ROTATIONS)]
	local defRot = pick(r, 6)
	local classForced = table.find(Drills.GUARDED, name) ~= nil
	local side = sideOf(team)
	local spec = Drills.attack({
		name = name,
		seed = seed,
		index = index,
		attacking = team,
		targetFor = function(contact: Vector3): Vector3?
			if not Drills.isSide(contact) then
				return nil
			end
			-- (a class drill: only the situation gate; the sim picks the cell from the hitter's own list)
			return Drills.shotTarget(shot, team, math.sign(contact.Z), ux, uz)
		end,
		feint = name == "tip",
		shot = shot,
		rotation = rot,
		defRotation = defRot,
		served = classForced, -- A-090 item 2: the guarded drills start from a real serve
		r = r,
	})
	if classForced then
		local attack = spec.start.attack :: MatchSim.DrillAttack
		attack.inClass = function(contact: Vector3, v0: Vector3): boolean
			return Drills.shotOf(contact, v0, "Spike", side) == shot
		end
	end
	return spec
end

-- Generated drills ------------------------------------------------------------------------------------------------

-- The pin of a contact in the hitter's own frame, as tests/HeatMapLog labels it ("left" / "middle" / "right"): facing
-- the net, team A's right is +Z, team B's is -Z; |Z| inside Bot.SealPinZ = middle.
function Drills.pinOf(contact: Vector3, team: string): string
	if not Drills.isPin(contact) then
		return "middle"
	end
	local right = if team == "A" then contact.Z > 0 else contact.Z < 0
	return if right then "right" else "left"
end

-- Attack drills from a tools/heatmap JSON (heatmap-<team>.json: the points `team` conceded): one drill per top cell,
-- `perCell` instances each. The defending team = the map's team. The attack is forced into a seeded point inside
-- the cell when the hitter's pin matches the cell's most common hitter pin (the breakdown's "<role> <pin>"; any pin
-- when it has none); a tip cell (how / shot "tip") forces a feint.
function Drills.fromHeatmap(json: { [string]: any }, seed: number, perCell: number, top: number?): { Spec }
	local team = json.team
	assert(team == "A" or team == "B", "Drills.fromHeatmap: the JSON has no team")
	local attacking = other(team)
	local cell, rows, cols = json.cell :: number, json.rows :: number, json.cols :: number
	local hl, hw = Court.halfLength(), Court.halfWidth()
	local out = {}
	for c, entry in json.top or {} do
		if top and c > top then
			break
		end
		local b = entry.breakdown or {}
		local pin = if type(b.hitter) == "string" then string.match(b.hitter, "(%a+)$") else nil
		local d0 = (entry.row - 1) * cell
		local l0 = (entry.col - 1) * cell - hw
		local d1 = if entry.row == rows then hl else math.min(d0 + cell, hl)
		local l1 = if entry.col == cols then hw else math.min(l0 + cell, hw)
		for i = 1, perCell do
			local index = c * 1000 + i
			local r = builderRng(seed, "heatmap", index)
			local depth = math.clamp(u(r, d0, d1), 1, hl - 0.5)
			local lateral = math.clamp(u(r, l0, l1), -hw + 0.5, hw - 0.5)
			-- HeatMap.toFrame inverted: A (depth, lateral) = (-x, z); B = (x, -z)
			local x = if team == "A" then -depth else depth
			local z = if team == "A" then lateral else -lateral
			local target = Vector3.new(x, BallSim.floorContactY(), z)
			table.insert(
				out,
				Drills.attack({
					name = `heatmap{team}r{entry.row}c{entry.col}`,
					seed = seed,
					index = index,
					attacking = attacking,
					targetFor = function(contact: Vector3): Vector3?
						if pin and Drills.pinOf(contact, attacking) ~= pin then
							return nil
						end
						return target
					end,
					feint = b.how == "tip" or b.shot == "tip",
					r = r,
				})
			)
		end
	end
	return out
end

-- Classification (pure, on decoded MatchLog events) --------------------------------------------------------------

-- A decoded MatchLog vector ({ x, y, z }) or a Vector3 -> a Vector3.
function Drills.vec(v: any): Vector3
	if typeof(v) == "Vector3" then
		return v
	end
	return Vector3.new(v[1], v[2], v[3])
end
local vec = Drills.vec

local function isAttack(kind: string?): boolean
	return kind == "Spike" or kind == "Feint"
end

-- The outcome of `attacking`'s attack in decoded events `evs`, reading from index `from` (the first event after the
-- start, or after the attack's touch in a full match; `own` = the attacking team's last touch before `from`, if any).
-- Returns nil while it isn't decided yet (the end rule keeps playing).
function Drills.attackOutcome(evs: { any }, from: number, attacking: string, own: any?): string?
	local last = own
	local blocked = false
	for i = from, #evs do
		local e = evs[i]
		if e.ev == "touch" and e.accepted then
			if e.team == attacking then
				if blocked then
					return "blocked" -- the attacking team plays it again off the block (covered)
				end
				last = e
			elseif e.kind == "Block" and not blocked then
				blocked = true
			else
				if blocked then
					return "blocked"
				end
				return if last and isAttack(last.kind) and not last.serve then "dug" else "free"
			end
		elseif e.ev == "point" then
			if e.team == attacking then
				return if last and isAttack(last.kind) and not last.serve then "kill" else "free"
			end
			return if blocked then "blocked" else "error"
		end
	end
	return nil
end

-- The landing of a touch path (its contact, v0, ball kind) on the floor, if unblocked.
local function landingOf(contact: Vector3, v0: Vector3, kind: string): Vector3
	local g, k = BallSim.feelFor(kind :: any)
	local _, pos = Trajectory.landing(Trajectory.new(contact, v0, 0, nil, g, k), BallSim.floorContactY())
	return pos
end

-- The shot class of an attack by the team on `side` (its court's X sign) from `contact` with `v0`: "tip" (a feint),
-- "deepCorner" (lands >= 48 deep and >= 18 wide, cross), "pinLine" (same Z sign as the contact, >= 15 wide),
-- "pinCross"; nil for a contact inside Drills.SIDE_Z of the centre line (A-225: was Bot.SealPinZ, the pins only) or a
-- ball that stays on our side.
function Drills.shotOf(contact: Vector3, v0: Vector3, kind: string, side: number): string?
	if not Drills.isSide(contact) then
		return nil
	end
	if kind == "Feint" then
		return "tip"
	end
	local land = landingOf(contact, v0, kind)
	local depth = -side * land.X
	if depth <= 0 then
		return nil
	end
	local same = math.sign(land.Z) == math.sign(contact.Z)
	if depth >= 48 and math.abs(land.Z) >= 18 and not same then
		return "deepCorner"
	elseif same and math.abs(land.Z) >= 15 then
		return "pinLine"
	end
	return "pinCross"
end

-- A pass's quality: 1 - (flat studs from `team`'s setter target to where the pass comes down through set height) /
-- PASS_SCALE, clamped to 0..1; 0 for a pass that never reaches set height or comes down on the other court.
function Drills.passQuality(contact: Vector3, v0: Vector3, kind: string, team: string): number
	local g, k = BallSim.feelFor(kind :: any)
	local traj = Trajectory.new(contact, v0, 0, nil, g, k)
	local t = Trajectory.timeAtHeight(traj, SET_CONTACT_Y)
	if not t then
		return 0
	end
	local p = Trajectory.positionAt(traj, t)
	local side = sideOf(team)
	if p.X * side <= 0 then
		return 0
	end
	local s = BotTeam.setterTarget(side)
	local d = Vector3.new(p.X - s.X, 0, p.Z - s.Z).Magnitude
	return math.clamp(1 - d / Drills.PASS_SCALE, 0, 1)
end

-- The receive outcome from index `from`: ace / serve_error / pass (with its quality); nil while undecided.
function Drills.receiveOutcome(evs: { any }, from: number, receiving: string): (string?, number?)
	for i = from, #evs do
		local e = evs[i]
		if e.ev == "touch" and e.accepted and e.team == receiving then
			return "pass", Drills.passQuality(vec(e.contact), vec(e.v0), e.kind, receiving)
		elseif e.ev == "point" then
			return if e.team == receiving then "serve_error" else "ace", nil
		end
	end
	return nil, nil
end

-- Default scores (the tuner's run file can weight outcomes differently): the defence's view for the attack drills
-- (1 = the attack didn't score), the attack's view for outOfSystem (1 = a kill), the pass quality for receive drills.
function Drills.score(name: string, outcome: string, quality: number?): number
	if outcome == "void" then
		return 0 / 0 -- NaN: not a sample
	elseif name == "receive" then
		return if outcome == "pass" then quality or 0 elseif outcome == "serve_error" then 1 else 0
	elseif name == "outOfSystem" then
		return if outcome == "kill" then 1 else 0
	end
	return if outcome == "kill" then 0 else 1
end

-- Running ----------------------------------------------------------------------------------------------------------

export type RunOptions = {
	fps: number?, -- default 60
	stillpointChance: number?, -- default 0: no Stillpoint in drills (its pick would replace the forced attack)
	teamParams: { [string]: { [string]: number } }?, -- MatchSim opts.teamParams
	latency: number?,
	gridPhase: number?, -- T-108 part 4: MatchSim opts.gridPhase (the clock-phase condition of a tuning run)
}

local function decodeFrom(sim: MatchSim.Sim, evs: { any })
	local lines = sim.events :: { string }
	for i = #evs + 1, #lines do
		evs[i] = MatchLog.decode(lines[i])
	end
end

-- A-090 item 2: the defenders' positions at an attack's contact. Hooks sim.onEvent (keeping any earlier hook): at
-- every accepted non-serve Spike / Feint, the flat studs from each bot of the other team to its base (the perimeter
-- defence spot of its court position, BotTeam.defenceSpot) at that instant. Returns event index -> distances (filled as
-- the sim plays). The same reader on both sides of the realism guard: full matches and drills.
function Drills.watchDefence(sim: MatchSim.Sim): { [number]: { number } }
	local samples: { [number]: { number } } = {}
	local s = sim :: any
	local prev = s.onEvent
	s.onEvent = function(line: string, index: number)
		if prev then
			prev(line, index)
		end
		if not string.find(line, "touch", 1, true) then
			return
		end
		local e = MatchLog.decode(line)
		if e.ev ~= "touch" or not e.accepted or e.serve or not isAttack(e.kind) then
			return
		end
		local out = {}
		for _, o in s.bots do
			if o.team ~= e.team then
				local base = BotTeam.defenceSpot(
					o.side,
					BotTeam.courtPosition(o.slot, s.serverIdx[o.team], s.opts.teamSize)
				)
				table.insert(out, Vector3.new(o.pos.X - base.X, 0, o.pos.Z - base.Z).Magnitude)
			end
		end
		samples[index] = out
	end
	return samples
end

-- The median of a list (nil when empty).
function Drills.median(list: { number }): number?
	if #list == 0 then
		return nil
	end
	local c = table.clone(list)
	table.sort(c)
	local m = (#c + 1) / 2
	return (c[math.floor(m)] + c[math.ceil(m)]) / 2
end

-- Where a drill's play starts and how far it is (pure, on decoded events `evs` so far):
--   a lead drill: the first event after the last lead touch (nil while the leads aren't all in);
--   a served drill: the first event after the attacking team's first accepted touch (the pass), with its quality;
--   voidWhy "no pass" = the point ended before the attacking team touched the ball (an ace / a serve error).
-- Returns (from?, pass?, voidWhy?).
function Drills.locate(
	evs: { any },
	attacking: string,
	leads: number,
	served: boolean
): (number?, number?, string?)
	local n = 0
	for i, e in evs do
		if served then
			if e.ev == "point" then
				return nil, nil, "no pass"
			elseif e.ev == "touch" and e.accepted and e.team == attacking then
				return i + 1, Drills.passQuality(vec(e.contact), vec(e.v0), e.kind, attacking), nil
			end
		elseif e.ev == "touch" then
			n += 1
			if n == leads then
				return i + 1, nil, nil
			end
		end
	end
	return nil, nil, nil
end

-- Plays `spec` on a fresh 6v6 sim (CRN on, recording) and classifies it. A served drill (spec.served) is void when
-- its pass is under PASS_MIN (stopped there: the tuner doesn't pay for the rest) or the serve never gets a pass.
function Drills.run(spec: Spec, o: RunOptions?): Result
	local opts = o or {}
	local sim = MatchSim.new({
		fps = opts.fps or 60,
		teamSize = 6,
		seed = spec.seed,
		record = true,
		crn = true,
		teamParams = opts.teamParams,
		latency = opts.latency,
		gridPhase = opts.gridPhase,
		stillpointChance = opts.stillpointChance or 0,
	})
	local defence = Drills.watchDefence(sim)
	local evs: { any } = {}
	local from: number? = nil
	local pass: number? = nil
	local voidWhy: string? = nil
	local attacking = spec.attacking
	local isReceive = spec.name == "receive"
	local served = spec.served == true
	local outcome: string? = nil
	local quality: number? = nil
	-- the outcome so far (nil = undecided); true when the drill is decided (incl. a void)
	local function classify(): boolean
		if from == nil then
			from, pass, voidWhy = Drills.locate(evs, attacking, #spec.start.lead, served)
			if voidWhy then
				return true
			end
			if from == nil then
				return false
			end
			if served and (pass :: number) < Drills.PASS_MIN then
				voidWhy = "pass"
				return true
			end
		end
		if isReceive then
			outcome, quality = Drills.receiveOutcome(evs, from :: number, attacking)
		else
			outcome = Drills.attackOutcome(evs, from :: number, attacking, nil)
		end
		return outcome ~= nil
	end
	-- a copy: the sim marks the forced set / attack used (a spec can be run again)
	local start: MatchSim.DrillStart = table.clone(spec.start)
	start.set = if spec.start.set then table.clone(spec.start.set) else nil
	start.attack = if spec.start.attack then table.clone(spec.start.attack) else nil
	start.stop = function(s: MatchSim.Sim): boolean
		decodeFrom(s, evs)
		return classify()
	end
	local winner = MatchSim.drill(sim, start)
	decodeFrom(sim, evs)
	if outcome == nil and voidWhy == nil then
		classify() -- the point ended inside the frame: classify the whole stream
	end
	local result = outcome or "error"
	if voidWhy then
		result = "void"
	elseif start.attack and start.attack.forced ~= true and not start.attack.classDenied then
		result = "void"
	end
	local shot: string? = nil
	local atContact: { number }? = nil
	if not isReceive then
		for i, e in evs do
			if
				e.ev == "touch"
				and e.accepted
				and e.team == attacking
				and isAttack(e.kind)
				and not e.serve
			then
				shot = Drills.shotOf(vec(e.contact), vec(e.v0), e.kind, sideOf(attacking))
				atContact = defence[i]
				break
			end
		end
	end
	local attack = start.attack
	return {
		outcome = result,
		score = Drills.score(spec.name, result, quality),
		quality = quality,
		forced = if attack then attack.forced else nil,
		classDenied = if attack then attack.classDenied else nil,
		shot = shot,
		winner = winner,
		hash = MatchLog.hash(MatchLog.join(sim.events :: { string })),
		events = sim.events :: { string },
		stats = sim.stats,
		pass = pass,
		voidWhy = voidWhy,
		defence = atContact,
	}
end

-- Full-match situations (the realism guard's side): every non-serve attack with a shot class, and its outcome by the
-- same classifier. `evs` = one match's decoded events. A-090 item 1: each situation also says whether it is the
-- drill's own situation:
--   firstBall  the receiving team's first attack of the rally (it received the serve and no other touch crossed yet;
--              in a drill stream, the attacking team's first attack after the lead pass)
--   pass       that possession's first touch (the pass) quality, Drills.passQuality; nil for a non-first-ball attack
--   rotation   the attacking team's rotation (lineup slot in position 1), followed through the "rotation" events from
--              the match start ({ A = 1, B = 1 }, MatchSim.new); nil in a drill stream (its rotation is set, not logged)
-- Returns { Situation }.
export type Situation = {
	shot: string,
	outcome: string,
	team: string,
	firstBall: boolean,
	pass: number?,
	rotation: number?,
	defence: { number }?, -- A-090 item 2: Drills.watchDefence's distances at the contact (when sampled)
}
function Drills.situations(evs: { any }, defence: { [number]: { number } }?): { Situation }
	local out: { Situation } = {}
	local serverIdx: { [string]: number } = { A = 1, B = 1 }
	local receiving: string? = nil -- the rally's receiving team while its first ball is still open
	local pass: number? = nil
	local rotation: number? = nil
	for i, e in evs do
		if e.ev == "rotation" then
			serverIdx[e.team] = e.server
		elseif e.ev == "rally" then
			local r = other(e.serving)
			receiving, pass = r, nil
			rotation = if e.drill == nil then serverIdx[r] else nil
		elseif e.ev == "point" then
			receiving = nil
		elseif e.ev == "touch" and e.accepted and not e.serve then
			local first = receiving ~= nil and e.team == receiving
			if receiving ~= nil and e.team ~= receiving then
				receiving = nil -- the other team touched it (a dig / block): no first ball any more
			elseif first and pass == nil then
				pass = Drills.passQuality(vec(e.contact), vec(e.v0), e.kind, e.team)
			end
			if isAttack(e.kind) then
				local shot = Drills.shotOf(vec(e.contact), vec(e.v0), e.kind, sideOf(e.team))
				if shot then
					local outcome = Drills.attackOutcome(evs, i + 1, e.team, e)
					if outcome then
						table.insert(out, {
							shot = shot,
							outcome = outcome,
							team = e.team,
							firstBall = first,
							pass = if first then pass else nil,
							rotation = if first then rotation else nil,
							defence = if defence then defence[i] else nil,
						})
					end
				end
				if first then
					receiving = nil
				end
			end
		end
	end
	return out
end

return Drills
