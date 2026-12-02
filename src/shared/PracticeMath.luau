--!strict
-- PracticeMath (T-013): where the practice ball machine launches from and how fast. Pure: no Instance / `game`.
--
-- The player trains on side A (-X); the machine stands on side B (+X). Every mode picks a start point p0, a target
-- point and a flight time, then BallSim.solveLaunch gives v0. Targets on the floor use the ball-centre contact
-- height (BallSim.floorContactY), so the planned landing is exactly the target.
--
--   Receive: serve-like ball from the machine (random Z) landing within ReceiveSpread of the player.
--   Set:     soft high ball from the machine landing SetLeadDistance in front (net-side) of the player.
--   Spike:   a set from a setter spot on side A whose apex is SpikeApexNetDistance from the net, above the
--            player's Z lane, at net top + Jump.RunMaxHeight x SpikeReachFraction (T-061: an approach spike jumps running) + SpikeApexAboveReach.
--   Block:   an attack hit from side B near the net at BlockSpikerHeight, straight down the player's Z lane at
--            BlockSpeed (straight-line distance / BlockSpeed = flight time).
-- Floor targets are pushed away from the net (per-mode MinNetDistance) and every target / lane Z is clamped to the
-- crossing space, so every ball clears the net and the antennas (the machine's Z range is inside it too).
--
-- `rand` returns uniform numbers in [0, 1) (Random:NextNumber on the server, fixed values in tests).
--
-- Ball feel (T-016, GDD 3.1b): each mode imitates a touch kind and flies with that kind's gravity + drag
-- (BallSim.feelFor): Receive -> "Serve" (a serve to receive), Set -> "Receive" (a pass to set), Spike -> "Set"
-- (a set to hit), Block -> "Spike" (an attack to block). The Launch carries kind / gravity / drag so the
-- server builds the trajectory with exactly the values the launch was solved for.

local BallSim = require("./BallSim")
local Config = require("./Config")
local Court = require("./Court")
local Tune = require("./Tune")
local Types = require("./Types")

export type Mode = "Off" | "Receive" | "Set" | "Spike" | "Block" | "Serve"

export type Launch = {
	p0: Vector3,
	v0: Vector3,
	target: Vector3, -- point the ball passes through at t0 + flightTime (landing point, or apex for Spike)
	flightTime: number,
	kind: Types.TouchKind, -- touch kind the ball imitates (its feel); BallService broadcasts it
	gravity: number,
	drag: number,
}

-- Touch kind whose ball feel a practice mode imitates.
local function feelKind(mode: Mode): Types.TouchKind
	local kind: Types.TouchKind = "Spike"
	if mode == "Receive" then
		kind = "Serve"
	elseif mode == "Set" then
		kind = "Receive"
	elseif mode == "Spike" then
		kind = "Set"
	end
	return kind
end

local PracticeMath = {}

PracticeMath.Modes = table.freeze({ "Off", "Receive", "Set", "Spike", "Block", "Serve" } :: { Mode })

-- T-082: practice opponents on side B (key 4 cycles them): T-068's static Stillpoint dummies, or 1 / 3 / 6 bots.
export type Opponents = "Off" | "Dummies" | "Bots1" | "Bots3" | "Bots6"

PracticeMath.Opponents = table.freeze({ "Off", "Dummies", "Bots1", "Bots3", "Bots6" } :: { Opponents })

function PracticeMath.isOpponents(value: unknown): boolean
	return type(value) == "string" and table.find(PracticeMath.Opponents, value :: any) ~= nil
end

-- Key 4: Off -> Dummies -> Bots1 -> Bots3 -> Bots6 -> Off.
function PracticeMath.nextOpponents(current: Opponents): Opponents
	local i = table.find(PracticeMath.Opponents, current) or 1
	return PracticeMath.Opponents[i % #PracticeMath.Opponents + 1]
end

-- How many bots a mode spawns (0 for Off / Dummies).
function PracticeMath.botCount(mode: Opponents): number
	return if mode == "Bots1" then 1 elseif mode == "Bots3" then 3 elseif mode == "Bots6" then 6 else 0
end

-- R-052: the server publishes both values as Workspace attributes (strings; the machine and the bots are
-- server-wide); the client's label renders only from them. R-056: NetPracticeHumans = the humans on team A (number).
PracticeMath.MODE_ATTRIBUTE = "NetPracticeMode"
PracticeMath.OPPONENTS_ATTRIBUTE = "NetPracticeOpponents"
PracticeMath.HUMANS_ATTRIBUTE = "NetPracticeHumans"

-- R-052: the practice label's text for a machine mode + opponents (the key hint is appended by the controller).
-- R-056: with 2+ humans on team A it reads "you + friend vs N bots" (nil / 0 / 1 humans: the old text).
function PracticeMath.label(mode: Mode, opponents: Opponents, serveHint: string, humans: number?): string
	local extra = if mode == "Serve" then `: {serveHint}` else ""
	local n = PracticeMath.botCount(opponents)
	local friends = (humans or 1) - 1
	local who = if friends == 1 then " you + friend" elseif friends > 1 then ` you + {friends} friends` else ""
	local vs = if opponents == "Dummies"
		then " + dummies"
		elseif n > 0 then `{if who ~= "" then ":" .. who else ""} vs {n} bot{if n > 1 then "s" else ""}`
		else ""
	return `Practice: {mode}{extra}{vs}`
end

-- R-056: the next lineup slot a human takes on a team of `n` (Bots N) when `taken` slots are in use: 2, 3, ..., n,
-- then 1 (the setter slot stays a bot while there is another free one), then n + 1, n + 2, ... (more humans than
-- slots, e.g. 2 v 1: practice allows it). In 1v1 the order is 1, 2, ...
function PracticeMath.nextHumanSlot(n: number, taken: { [number]: boolean }): number
	if n >= 2 then
		for slot = 2, n do
			if not taken[slot] then
				return slot
			end
		end
	end
	if n >= 1 and not taken[1] then
		return 1
	end
	local slot = math.max(n, 1) + 1
	while taken[slot] do
		slot += 1
	end
	return slot
end

export type Lineup = { humans: { number }, mates: number }

-- R-056: a fresh Bots N start with `nHumans` humans on team A: their lineup slots (in join order) and how many bot
-- teammates fill the rest (N - humans, min 0). 0 humans = spectate (N mates).
function PracticeMath.lineup(nHumans: number, n: number): Lineup
	local taken: { [number]: boolean } = {}
	local slots: { number } = {}
	for _ = 1, nHumans do
		local s = PracticeMath.nextHumanSlot(n, taken)
		taken[s] = true
		table.insert(slots, s)
	end
	return { humans = slots, mates = math.max(n - nHumans, 0) }
end

-- R-052: an attribute value as a mode / opponents (anything else = "Off").
function PracticeMath.asMode(value: unknown): Mode
	return if PracticeMath.isMode(value) then value :: Mode else "Off"
end
function PracticeMath.asOpponents(value: unknown): Opponents
	return if PracticeMath.isOpponents(value) then value :: Opponents else "Off"
end

function PracticeMath.isMode(value: unknown): boolean
	return type(value) == "string" and table.find(PracticeMath.Modes, value :: any) ~= nil
end

local function clampLane(z: number): number
	local half = BallSim.crossingHalfWidth()
	return math.clamp(z, -half, half)
end

-- Floor target on side A: X pushed to at most -minNetDistance, Z inside the crossing space.
local function floorTarget(x: number, z: number, minNetDistance: number): Vector3
	return Vector3.new(math.min(x, -minNetDistance), BallSim.floorContactY(), clampLane(z))
end

local function machineStart(rand: () -> number): Vector3
	local p = Config.Practice
	local z = (rand() * 2 - 1) * p.MachineZRange
	return Vector3.new(p.MachineNetDistance, p.MachineHeight, z)
end

-- Apex height of the Spike-mode set.
function PracticeMath.spikeApexY(): number
	local p = Config.Practice
	return Court.netTopY() + Tune.get("Jump.RunMaxHeight") * p.SpikeReachFraction + p.SpikeApexAboveReach
end

-- T-048: does `mode` run the ball machine? ("Off" doesn't; "Serve" hands the player the ball instead.)
function PracticeMath.hasMachine(mode: Mode): boolean
	return mode ~= "Off" and mode ~= "Serve"
end

-- Launch for `mode` (a machine mode, see hasMachine) aimed at a player standing at `playerPos` (only X/Z are used).
function PracticeMath.launch(mode: Mode, playerPos: Vector3, rand: () -> number): Launch
	assert(PracticeMath.hasMachine(mode), `PracticeMath.launch: mode {mode} has no launch`)
	local p = Config.Practice
	local kind: Types.TouchKind = feelKind(mode)
	local g, k = BallSim.feelFor(kind)
	local p0: Vector3
	local target: Vector3
	local flightTime: number

	if mode == "Receive" then
		p0 = machineStart(rand)
		local angle = rand() * 2 * math.pi
		local r = math.sqrt(rand()) * p.ReceiveSpread -- uniform over the disc
		target = floorTarget(
			playerPos.X + r * math.cos(angle),
			playerPos.Z + r * math.sin(angle),
			p.ReceiveMinNetDistance
		)
		flightTime = BallSim.flightTime(Tune.get("Practice.ReceiveFlightTime")) -- T-038; T-140 ball time
	elseif mode == "Set" then
		p0 = machineStart(rand)
		target = floorTarget(playerPos.X + p.SetLeadDistance, playerPos.Z, p.SetMinNetDistance)
		flightTime = BallSim.flightTime(Tune.get("Practice.SetFlightTime")) -- T-038; T-140 ball time
	elseif mode == "Spike" then
		local laneZ = clampLane(playerPos.Z)
		p0 = Vector3.new(-p.SpikeSetterNetDistance, p.SpikeSetterHeight, laneZ)
		local apexY = PracticeMath.spikeApexY()
		target = Vector3.new(-p.SpikeApexNetDistance, apexY, laneZ)
		-- rising the whole way: target is the apex
		flightTime = BallSim.apexDuration(BallSim.apexLaunchSpeed(apexY - p0.Y, g, k), g, k)
	else
		local laneZ = clampLane(playerPos.Z)
		p0 = Vector3.new(p.BlockSpikerNetDistance, p.BlockSpikerHeight, laneZ)
		target = floorTarget(playerPos.X, laneZ, p.BlockMinNetDistance)
		flightTime = (target - p0).Magnitude / BallSim.ballSpeed(p.BlockSpeed) -- T-140 ball speed
	end

	return {
		p0 = p0,
		v0 = BallSim.solveLaunch(p0, target, flightTime, g, k),
		target = target,
		flightTime = flightTime,
		kind = kind,
		gravity = g,
		drag = k,
	}
end

return PracticeMath
