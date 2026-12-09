--!strict
-- StillpointMath (T-068, GDD 3.12b Stillpoint part 2): the coverage map and the pick rules. Pure: no Instance / `game`
-- access (loads in Lune).
--
-- Coverage (computed once by the hitter's client at the freeze): cells of Techniques.Stillpoint.CellSize over the
-- opponent's half, in bounds (StillpointMath.cellCentres). For each cell centre the path is
-- TouchMath.buildSpikeTo(contact, cell, power, side); no path -> the cell isn't drawn. Covered (blue) if the path, swept
-- in Techniques.Stillpoint.PathSegments straight pieces from the contact to the landing, touches
--   (a) the block box (TouchMath.blockSweepFraction) of a defender whose block is active (`block` = true), or
--   (b) the receive box (TouchMath.receiveSweepFraction) of a grounded defender (`receive` = true; A-043: "a receiver
--       standing still" is on the floor, an airborne defender counts only through an active block box) at its frozen
--       root and facing,
--   (c) T-092: the dive box (TouchMath.diveBox) of a defender mid-dive at the freeze, moved along its lunge
--       (DiveMath.predictedRoot) and only while its hit window holds at the ball's time (a diver has no other box),
-- each with the defender's Zone hitbox multiplier (R-041: StillpointMath.zoneHitboxMult of its NetZoneUntil), the same swept-box tests TouchService uses (ball radius added, no latency tolerance). Otherwise open (red).
--
-- R-042: a path piece whose chord passes within the piece's sag bound of a box edge is re-tested in
-- finer sub-pieces (REFINE_LEVELS), so a path grazing a box edge isn't lost in a chord's sag. An airborne defender with `motion`
-- (the velocity the freeze stored) is tested by the ball's move relative to the root it will have after the unfreeze
-- (JumpMath.rootAt, the floated jump's gravity); grounded defenders stay where they stand.
--
-- Pick (server): StillpointMath.pickTargetReason checks the untrusted target, StillpointMath.pickReason orders the
-- checks (not_frozen, wrong_player, late, malformed / out_of_court, no_path). T-268 K3: "late" is past untilT plus
-- StillpointMath.pickGrace (the hitter's uplink, capped at MaxRewind), so a click made before the countdown ends counts.
-- R-246 item 5: the pick carries its click time (`clientTime`, StillpointMath.pickStamp clamps it); a stamped click at /
-- after untilT is "late" too (the countdown the hitter saw), and the client stops sending once its countdown is over
-- (StillpointMath.clickTooLate).

local Config = require("./Config")
local Court = require("./Court")
local TouchMath = require("./TouchMath")
local Trajectory = require("./Trajectory")
local BallSim = require("./BallSim")
local Zone = require("./Zone")
local JumpMath = require("./JumpMath")
local DiveMath = require("./DiveMath")
local BotTeam = require("./BotTeam")
local Tune = require("./Tune")

local StillpointMath = {}

-- A defender as the map sees it: frozen root CFrame, whether its block box is active, whether its receive box counts
-- (grounded at the freeze, A-043), its Zone hitbox multiplier, and (R-042, airborne only) how it moves after the
-- unfreeze.
export type Motion = {
	vel: Vector3, -- root velocity stored by the freeze (Net.Freeze defenders)
	g: number, -- character gravity (Workspace.Gravity)
	w: number, -- jump float window (JumpMath.windowFromTime)
	c: number, -- Jump.FloatGravityCut
	floorY: number, -- standing root height (it lands there)
	-- T-104 part 2: a gliding bot blocker's flat steer after the unfreeze (JumpMath.steer at `accel`; nil = vel kept)
	steer: { JumpMath.Steer }?,
	accel: number?,
}

export type Defender = {
	root: CFrame,
	block: boolean,
	receive: boolean,
	hitboxMult: number,
	motion: Motion?,
	lean: number?, -- T-104 part 2: the block box's lean side (TouchMath.blockBox; nil / 0 = upright)
	dive: DiveView?, -- T-092: mid-dive at the freeze (no block / receive box; the dive box while its hit window holds)
}

-- T-092: a diver as the map sees it, on the pick flight's own clock (0 = the unfreeze; game time stands still in the
-- freeze): the dive started `from` seconds from there (<= 0 for a dive under way), along the flat unit `dir`, its root at
-- `start` then. Its dive box (TouchMath.diveBox at DiveMath.predictedRoot(start, dir, dt - from), facing `dir`) exists
-- while DiveMath.inHitWindow(dt, from) holds and nowhere else.
export type DiveView = {
	from: number,
	dir: Vector3,
	start: Vector3,
}

-- R-042: a path piece near a defender is split into REFINE_LEVELS[1] sub-pieces, each of those still near into
-- REFINE_LEVELS[2], ... (8 pieces x 6 x 5 = the 240-chord reference grid near a box; chord sag there ≈ 2e-4 stud).
-- {} = the plain T-068 chords.
StillpointMath.REFINE_LEVELS = { 6, 5 }
-- R-042: slack added to a piece's sag bound (studs).
local SAG_SLACK = 0.05
-- R-155: how far apart the map's verdict and the real path may be at a box's surface (studs). The finest pieces above
-- decide by the plain chord, which can sit up to its sag (≈ 2e-4) nearer a box than the arc (seed 8522 crn=1: a blue
-- receive cell whose arc missed the box by < 2e-5). A check of the map against the flown path (MatchSim's pick
-- check) counts a miss or a touch within this band as agreement. 5x the finest sag bound; a TouchMath box is never
-- this close to a different verdict in play (the server's Net.HitTolerance is 1 stud).
StillpointMath.EDGE_TOLERANCE = 0.001

export type Cell = {
	pos: Vector3, -- cell centre on the floor (Y = 0)
	covered: boolean,
	reason: string?, -- "block" | "receive" | "dive" (T-092) when covered
	traj: Trajectory.Trajectory?, -- T-083: the cell's spike path (StillpointMath.coverage sets it; botPick scores it)
	flight: number?, -- T-083: its flight time to the landing
}

export type PickFacts = {
	frozen: boolean, -- a freeze is running
	isHitter: boolean, -- the sender is the frozen hitter
	realNow: number,
	untilT: number, -- the pick deadline (the hitter's countdown end)
	grace: number?, -- T-268 K3: StillpointMath.pickGrace (nil = 0): a pick arriving before untilT + grace is in time
	stamp: number?, -- R-246: the click's real time (StillpointMath.pickStamp; nil = unstamped: the arrival bound only)
	targetReason: string?, -- StillpointMath.pickTargetReason (nil = fine)
	hasPath: boolean, -- TouchMath.buildSpikeTo found a path (only looked at when everything before passed)
}

-- Cell centres over the opponent's half of a hitter on `side` (-1 = A, +1 = B): X runs from the net to the
-- opponent's baseline, Z across the court, every centre inside the court (Court.isIn). Y = 0.
function StillpointMath.cellCentres(side: number, cellSize: number): { Vector3 }
	local cells = {}
	local hl, hw = Court.halfLength(), Court.halfWidth()
	local nx = math.floor(hl / cellSize + 1e-9)
	local nz = math.floor(2 * hw / cellSize + 1e-9)
	local z0 = -nz * cellSize / 2
	for i = 0, nx - 1 do
		local x = -side * (i + 0.5) * cellSize
		for j = 0, nz - 1 do
			local pos = Vector3.new(x, 0, z0 + (j + 0.5) * cellSize)
			if Court.isIn(pos) then
				table.insert(cells, pos)
			end
		end
	end
	return cells
end

-- The cell centre a floor point falls in (same grid as cellCentres), or nil if that's not one of its cells.
function StillpointMath.snapToCell(pos: Vector3, side: number, cellSize: number): Vector3?
	local hw = Court.halfWidth()
	local nx = math.floor(Court.halfLength() / cellSize + 1e-9)
	local nz = math.floor(2 * hw / cellSize + 1e-9)
	local z0 = -nz * cellSize / 2
	local i = math.floor(-side * pos.X / cellSize)
	local j = math.floor((pos.Z - z0) / cellSize)
	if i < 0 or i >= nx or j < 0 or j >= nz then
		return nil
	end
	local centre = Vector3.new(-side * (i + 0.5) * cellSize, 0, z0 + (j + 0.5) * cellSize)
	return if Court.isIn(centre) then centre else nil
end

-- A defender's boxes, built once per map (TouchMath.hitShape "Block" / "Receive", the shapes TouchService tests; T-111
-- part 1b: a Box or a Sphere) plus a bounding sphere around them (ball radius included) so most path pieces skip the
-- slab test.
export type DefenderBoxes = {
	boxes: { { kind: string, shape: TouchMath.Shape, cframe: CFrame, size: Vector3 } },
	centre: Vector3,
	radius: number,
	pos: Vector3, -- frozen root position
	motion: Motion?,
	dive: DiveView?, -- T-092: the boxes are the dive box at `pos` (the lunge root at 0), moved by the lunge, window-clipped
	wall: Wall?, -- T-209: the net wall this root can run into after the unfreeze (nil = it has no speed toward / along X)
}

-- T-209: the net wall (T-128, Court.netClear) stops a moving root on its own side, in the air and in a lunge, exactly as
-- BotDriver.airRoot / the driver's lunge root and a player's body are stopped. `side` = the root's side (+1 / -1),
-- `limit` = the closest its X comes to the net plane (netClear, or where it already is when a physics root sits a hair
-- inside that), `speed` = a bound on its X speed (studs/s; the chord test's allowance for the stop, a velocity kink).
export type Wall = { side: number, limit: number, speed: number }

local function wallOf(x: number, speed: number): Wall?
	if x == 0 or speed <= 0 then
		return nil
	end
	local side = if x > 0 then 1 else -1
	return { side = side, limit = math.min(Court.netClear(), x * side), speed = speed }
end

-- T-209: `p` kept behind the wall (unchanged with no wall).
local function behindWall(w: Wall?, p: Vector3): Vector3
	if w and p.X * w.side < w.limit then
		return Vector3.new(w.side * w.limit, p.Y, p.Z)
	end
	return p
end

-- T-209: the wall of a defender: a diver's from its lunge (peak speed 2 x Distance / Duration along `dir`), an airborne
-- mover's from its stored velocity and its steer targets.
local function wallFor(d: Defender): Wall?
	local dive = d.dive
	if dive then
		local peak = 2 * Tune.get("Dive.Distance") / Tune.get("Dive.Duration")
		return wallOf(dive.start.X, peak * math.abs(dive.dir.X))
	end
	local m = d.motion
	if not m then
		return nil
	end
	local speed = math.abs(m.vel.X)
	if m.steer then
		for _, s in m.steer do
			speed = math.max(speed, math.abs(s.target.X))
		end
	end
	return wallOf(d.root.Position.X, speed)
end

-- T-092: the lunge root of a diver `dt` seconds after the unfreeze (no net wall: see behindWall).
local function diveRoot(v: DiveView, dt: number): Vector3
	return DiveMath.predictedRoot(v.start, v.dir, dt - v.from)
end

-- T-092: the hit window [w0, w1] on the pick flight's clock (DiveMath.inHitWindow's edges).
function StillpointMath.diveWindow(v: DiveView): (number, number)
	return v.from, v.from + Tune.get("Dive.Duration") + Tune.get("Dive.HitWindowAfter")
end

-- R-050: `blockSafety` (studs, default 0) grows every block box on each side, so the map rounds a near graze of a
-- moving blocker toward blue (covered). The map passes Techniques.Stillpoint.MapBlockSafety; receive boxes and the
-- server's real block are never grown.
function StillpointMath.prepare(defenders: { Defender }, blockSafety: number?): { DefenderBoxes }
	local out = {}
	local inflate = BallSim.radius()
	local grow = Vector3.one * 2 * math.max(blockSafety or 0, 0)
	for _, d in defenders do
		local boxes = {}
		local dive = d.dive
		local pos = d.root.Position
		local wall = wallFor(d)
		if dive then
			-- T-092: a diver has only its dive box (no block, no receive), built at its lunge root at the unfreeze
			pos = behindWall(wall, diveRoot(dive, 0))
			local shape = TouchMath.hitShape("Dive", CFrame.lookAt(pos, pos + dive.dir), d.hitboxMult)
			table.insert(boxes, { kind = "dive", shape = shape, cframe = shape.cframe, size = shape.size })
		elseif d.block then
			local shape = table.clone(TouchMath.hitShape("Block", d.root, d.hitboxMult, d.lean))
			shape.size += grow
			if shape.sphere then
				shape.radius += math.max(blockSafety or 0, 0)
			end
			table.insert(boxes, { kind = "block", shape = shape, cframe = shape.cframe, size = shape.size })
		end
		if d.receive and not dive then
			local shape = TouchMath.hitShape("Receive", d.root, d.hitboxMult)
			table.insert(boxes, { kind = "receive", shape = shape, cframe = shape.cframe, size = shape.size })
		end
		if #boxes == 0 then
			continue -- airborne and not blocking: covers nothing
		end
		-- Sphere around every box corner.
		local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
		for _, b in boxes do
			local h = b.size / 2 + Vector3.one * inflate
			for _, sx in { -1, 1 } do
				for _, sy in { -1, 1 } do
					for _, sz in { -1, 1 } do
						local corner = b.cframe:PointToWorldSpace(Vector3.new(h.X * sx, h.Y * sy, h.Z * sz))
						lo, hi = lo:Min(corner), hi:Max(corner)
					end
				end
			end
		end
		local centre = (lo + hi) / 2
		table.insert(out, {
			boxes = boxes,
			centre = centre,
			radius = (hi - centre).Magnitude,
			pos = pos,
			motion = if dive then nil else d.motion,
			dive = dive,
			wall = wall,
		})
	end
	return out
end

-- Distance^2 from point c to the segment a -> b (scalars).
local function segmentDistance2(
	ax: number,
	ay: number,
	az: number,
	bx: number,
	by: number,
	bz: number,
	c: Vector3
): number
	local dx, dy, dz = bx - ax, by - ay, bz - az
	local fx, fy, fz = c.X - ax, c.Y - ay, c.Z - az
	local len2 = dx * dx + dy * dy + dz * dz
	local s = if len2 > 1e-12 then math.clamp((fx * dx + fy * dy + fz * dz) / len2, 0, 1) else 0
	local ex, ey, ez = fx - dx * s, fy - dy * s, fz - dz * s
	return ex * ex + ey * ey + ez * ez
end

-- How far a prepared defender's root would have moved `dt` seconds after the unfreeze with no net wall in its way.
local function freeOffset(d: DefenderBoxes, dt: number): Vector3
	local dive = d.dive
	if dive then
		return diveRoot(dive, dt) - d.pos -- T-092: the lunge (flat; 0 before the dive starts, Distance after its end)
	end
	local m = d.motion
	if not m then
		return Vector3.zero
	end
	local off = JumpMath.rootAt(d.pos, m.vel, dt, m.g, m.w, m.c, m.floorY) - d.pos
	local steer = m.steer
	if steer and m.accel then
		local flat = JumpMath.steer(m.vel, dt, steer, m.accel)
		return Vector3.new(flat.X, off.Y, flat.Z)
	end
	return off
end

-- R-042: how far a prepared defender's root has moved `dt` seconds after the unfreeze (zero when it doesn't move).
-- T-209: never through the net wall: a blocker carried toward the net by a running jump, or a diver lunging at it,
-- stops at Court.netClear() as the real body does (BotDriver.airRoot, the lunge's wall cut).
function StillpointMath.offsetAt(d: DefenderBoxes, dt: number): Vector3
	local off = freeOffset(d, dt)
	local w = d.wall
	if w and (d.pos.X + off.X) * w.side < w.limit then
		return Vector3.new(w.side * w.limit - d.pos.X, off.Y, off.Z)
	end
	return off
end

-- T-104 part 2: a payload entry's steer list (untrusted): an array of at most 16 { at = finite number >= 0, target =
-- finite flat Vector3 }, ascending in `at`; anything else -> nil (the plain motion).
function StillpointMath.parseSteer(v: unknown): { JumpMath.Steer }?
	if type(v) ~= "table" then
		return nil
	end
	local list = v :: { [any]: unknown }
	local n = #list
	if n == 0 or n > 16 then
		return nil
	end
	local out: { JumpMath.Steer } = {}
	local last = -math.huge
	for i = 1, n do
		local e = list[i]
		if type(e) ~= "table" then
			return nil
		end
		local at, target = (e :: any).at, (e :: any).target
		if type(at) ~= "number" or at ~= at or at < 0 or at == math.huge or at < last then
			return nil
		end
		if typeof(target) ~= "Vector3" then
			return nil
		end
		local tv = target :: Vector3
		if tv.X ~= tv.X or tv.Z ~= tv.Z or math.abs(tv.X) == math.huge or math.abs(tv.Z) == math.huge then
			return nil
		end
		last = at
		table.insert(out, { at = at, target = Vector3.new(tv.X, 0, tv.Z) })
	end
	return out
end

-- Does the path `traj` (from its t0 to its landing) touch a prepared defender's block box (active only) or receive
-- box? The swept test is TouchMath.segmentHitsBox with the ball radius added, as in TouchMath.blockSweepFraction /
-- receiveSweepFraction (no latency tolerance). Returns "block", "receive", "dive" (T-092) or nil.
-- R-042: `segments` coarse pieces, each with a sag bound s (how far the real path can be from its chord): a chord
-- that touches a box shrunk by s is covered, one that misses the box grown by s is not, and only the pieces in
-- between are split by StillpointMath.REFINE_LEVELS (the finest pieces: the plain chord test). A moving defender:
-- the ball's move relative to its root (JumpMath.rootAt at both ends), its gravity added to the sag bound.
function StillpointMath.pathCoveredByPrepared(
	traj: Trajectory.Trajectory,
	prepared: { DefenderBoxes },
	segments: number,
	flight: number? -- the flight time to the landing when known (buildSpikeTo's third result)
): string?
	local span = flight or (Trajectory.landing(traj, BallSim.floorContactY()) - traj.t0)
	local inflate = BallSim.radius()
	-- Path samples in scalar maths (the Trajectory formulas for a path without curves; with curves, positionAt).
	local p0, v0, g, k = traj.p0, traj.v0, traj.gravity, traj.drag
	local dragged = k >= Trajectory.DRAG_EPSILON
	local vty = if dragged then -g / k else 0
	local curved = traj.curves ~= nil
	local function sample(dt: number): (number, number, number)
		if curved then
			local q = Trajectory.positionAt(traj, traj.t0 + dt)
			return q.X, q.Y, q.Z
		end
		if dragged then
			local reach = (1 - math.exp(-k * dt)) / k
			return p0.X + v0.X * reach, p0.Y + vty * dt + (v0.Y - vty) * reach, p0.Z + v0.Z * reach
		end
		return p0.X + v0.X * dt, p0.Y + v0.Y * dt - 0.5 * g * dt * dt, p0.Z + v0.Z * dt
	end
	-- R-042: acceleration bound for a chord's sag (accel · dt² / 8): gravity + drag x a speed bound. Curves add the
	-- measured mid-chord deviation. A moving defender adds its own gravity (the ball's path relative to it is tested).
	local accel = math.abs(g) + (if dragged then k * (v0.Magnitude + math.abs(g) * span) else 0)
	local levels = StillpointMath.REFINE_LEVELS

	-- The piece ta -> tb (chord a -> b) against d's boxes. sag = 0: the plain chord test (the finest level). sag > 0:
	-- (kind, true) when the chord touches a box shrunk by sag (the real path does too), (nil, true) when it only
	-- touches a box grown by sag (undecided: split), (nil, false) when it misses the grown boxes (the path does too).
	local function classify(
		d: DefenderBoxes,
		ta: number,
		tb: number,
		ax: number,
		ay: number,
		az: number,
		bx: number,
		by: number,
		bz: number,
		sag: number
	): (string?, boolean)
		local from, to = Vector3.new(ax, ay, az), Vector3.new(bx, by, bz)
		local dive = d.dive
		if dive then
			-- T-092: only the part of the piece inside the dive's hit window counts (the chord clipped at the
			-- window's edges; the sag bound covers the chord vs the path there as anywhere else)
			local w0, w1 = StillpointMath.diveWindow(dive)
			if tb < w0 or ta > w1 then
				return nil, false
			end
			local piece = tb - ta
			if piece > 0 and (ta < w0 or tb > w1) then
				local s0 = math.max((w0 - ta) / piece, 0)
				local s1 = math.min((w1 - ta) / piece, 1)
				local a, b = from, to
				from, to = a:Lerp(b, s0), a:Lerp(b, s1)
				ta, tb = ta + piece * s0, ta + piece * s1
			end
			from -= StillpointMath.offsetAt(d, ta)
			to -= StillpointMath.offsetAt(d, tb)
		elseif d.motion then
			from -= StillpointMath.offsetAt(d, ta)
			to -= StillpointMath.offsetAt(d, tb)
		end
		local reach = d.radius + sag
		if segmentDistance2(from.X, from.Y, from.Z, to.X, to.Y, to.Z, d.centre) > reach * reach then
			return nil, false
		end
		local undecided = false
		for _, b in d.boxes do
			if TouchMath.segmentHitsShape(from, to, b.shape, inflate + sag) then
				if sag <= 0 then
					return b.kind, true
				end
				local minHalf = if b.shape.sphere
					then b.shape.radius
					else math.min(b.size.X, b.size.Y, b.size.Z) / 2
				if
					inflate - sag > -minHalf
					and TouchMath.segmentHitsShape(from, to, b.shape, inflate - sag)
				then
					return b.kind, true
				end
				undecided = true
			end
		end
		return nil, undecided
	end

	-- d against the piece ta -> tb at refinement `level`: decided by classify, or split by levels[level] when
	-- undecided; past the last level the plain chord decides.
	local function hits(
		d: DefenderBoxes,
		level: number,
		ta: number,
		tb: number,
		ax: number,
		ay: number,
		az: number,
		bx: number,
		by: number,
		bz: number
	): string?
		local n = levels[level]
		if not n then
			return (classify(d, ta, tb, ax, ay, az, bx, by, bz, 0))
		end
		local dt = tb - ta
		local motion = d.motion
		-- T-104 part 2: a gliding defender's air control adds up to its steer accel
		local own = if motion
			then motion.g + (if motion.steer and motion.accel then motion.accel else 0)
			elseif d.dive then 2
				* Tune.get("Dive.Distance")
				/ Tune.get("Dive.Duration") ^ 2 -- T-092: the lunge's braking
			else 0
		local sag = (accel + own) * dt * dt / 8 + SAG_SLACK
		-- T-209: a root that can reach the net wall inside this piece stops there (and may leave it again): up to two
		-- velocity kinks of at most wall.speed, each bending the path up to speed x dt / 4 off its chord.
		local wall = d.wall
		if wall and (d.pos.X + freeOffset(d, ta).X) * wall.side - wall.limit <= wall.speed * dt then
			sag += wall.speed * dt / 2
		end
		if curved then
			local mx, my, mz = sample((ta + tb) / 2)
			local dx, dy, dz = mx - (ax + bx) / 2, my - (ay + by) / 2, mz - (az + bz) / 2
			sag += 1.5 * math.sqrt(dx * dx + dy * dy + dz * dz)
		end
		local kind, undecided = classify(d, ta, tb, ax, ay, az, bx, by, bz, sag)
		if kind or not undecided then
			return kind
		end
		local h = dt / n
		local sx, sy, sz = ax, ay, az
		for i = 1, n do
			local t0 = ta + h * (i - 1)
			local t1, ex, ey, ez
			if i == n then
				t1, ex, ey, ez = tb, bx, by, bz
			else
				t1 = ta + h * i
				ex, ey, ez = sample(t1)
			end
			local subKind = hits(d, level + 1, t0, t1, sx, sy, sz, ex, ey, ez)
			if subKind then
				return subKind
			end
			sx, sy, sz = ex, ey, ez
		end
		return nil
	end

	local piece = span / segments
	local ax, ay, az = p0.X, p0.Y, p0.Z
	for s = 1, segments do
		local ta, tb = piece * (s - 1), piece * s
		local bx, by, bz = sample(tb)
		for _, d in prepared do
			local kind = hits(d, 1, ta, tb, ax, ay, az, bx, by, bz)
			if kind then
				return kind
			end
		end
		ax, ay, az = bx, by, bz
	end
	return nil
end

-- pathCoveredByPrepared for raw defenders (prepares them each call; the map prepares once).
function StillpointMath.pathCoveredBy(
	traj: Trajectory.Trajectory,
	defenders: { Defender },
	segments: number
): string?
	return StillpointMath.pathCoveredByPrepared(traj, StillpointMath.prepare(defenders), segments)
end

-- The coverage map from `contact` for a hitter on `side` at touch power `power` (cells with no legal path left out).
-- `yield` (optional) is called after every `yieldEvery` cells, so a client can spread the work over frames
-- (the caller passes task.wait; tests pass nothing).
function StillpointMath.coverage(
	contact: Vector3,
	side: number,
	power: number,
	defenders: { Defender },
	cellSize: number,
	yieldEvery: number?,
	yield: (() -> ())?
): { Cell }
	local out = {}
	local segments = Config.Techniques.Stillpoint.PathSegments
	local prepared = StillpointMath.prepare(defenders, Tune.get("Techniques.Stillpoint.MapBlockSafety"))
	for n, pos in StillpointMath.cellCentres(side, cellSize) do
		if yield and yieldEvery and n % yieldEvery == 0 then
			yield()
		end
		local traj, _, flight = TouchMath.buildSpikeTo(contact, pos, power, side)
		if traj then
			local reason = StillpointMath.pathCoveredByPrepared(traj, prepared, segments, flight)
			table.insert(
				out,
				{ pos = pos, covered = reason ~= nil, reason = reason, traj = traj, flight = flight }
			)
		end
	end
	return out
end

-- Is a root standing at height `rootY` airborne? (above `standingY`, the standing root height, by more than `margin`)
function StillpointMath.rootAirborne(rootY: number, standingY: number, margin: number): boolean
	return rootY - standingY > margin
end

-- R-041: a defender's hitbox multiplier at the frozen game instant from its replicated NetZoneUntil attribute (game
-- time its Zone ends, 0 / nil = inactive): Zone.HitboxMultiplier while active, else 1 (as TouchService uses).
function StillpointMath.zoneHitboxMult(zoneUntil: unknown, gameT: number): number
	if type(zoneUntil) ~= "number" then
		return 1
	end
	return if Zone.activeAt(zoneUntil, gameT) then Config.Zone.HitboxMultiplier else 1
end

-- R-048: the floated jump's gravity a defender's motion uses (Workspace.Gravity, JumpMath.windowFromTime, the cut).
-- T-241: rw / rc = a running jump's window / cut (Jump.RunFloatGravityCut), used for an entry with `run`; nil = w / c.
export type Gravity = { g: number, w: number, c: number, rw: number?, rc: number? }

-- T-092: a payload entry's `dive` (untrusted): { at = finite game time, dir = finite flat unit Vector3, start = finite
-- Vector3 } -> the map's DiveView on the pick flight's clock (from = at - gameT); anything else -> nil (the field is
-- dropped, the entry stays).
local DIR_SLACK = 1e-3
local function finite3(v: Vector3): boolean
	return v.X == v.X
		and v.Y == v.Y
		and v.Z == v.Z
		and math.abs(v.X) ~= math.huge
		and math.abs(v.Y) ~= math.huge
		and math.abs(v.Z) ~= math.huge
end
function StillpointMath.parseDive(v: unknown, gameT: number): DiveView?
	if type(v) ~= "table" then
		return nil
	end
	local at, dir, start = (v :: any).at, (v :: any).dir, (v :: any).start
	if type(at) ~= "number" or at ~= at or math.abs(at) == math.huge then
		return nil
	end
	if typeof(dir) ~= "Vector3" or typeof(start) ~= "Vector3" then
		return nil
	end
	local d, s = dir :: Vector3, start :: Vector3
	if not finite3(d) or not finite3(s) then
		return nil
	end
	if math.abs(d.Y) > DIR_SLACK or math.abs(d.Magnitude - 1) > DIR_SLACK then
		return nil
	end
	return { from = (at :: number) - gameT, dir = Vector3.new(d.X, 0, d.Z).Unit, start = s }
end

-- R-048 default standing root height when a payload entry has none (T-062 rig: hip 2 + half of a 2-stud root).
StillpointMath.DEFAULT_STAND_Y = 3

-- R-048: the map's defenders from the server's freeze payload (Net.Freeze `defenders`, one entry per player, bot and
-- dummy: { pos, vel, facing?, airborne?, block?, zoneUntil?, standY? }), the single source both the hitter's client and a
-- bot's pick use. Untrusted shape: an entry that isn't a table with Vector3 pos / vel is skipped. Only defenders on the
-- other side of `side` count (TouchMath.blockerSide of their root). Root = pos facing `facing` (flat; default toward the
-- hitter's court); block box = the server's `block` (already TouchMath.blockActive there); receive box only when
-- grounded (A-043); hitbox x Zone at `gameT` (R-041); an airborne one with a non-zero velocity moves after the unfreeze
-- (R-042 Motion, landing at standY). T-092: a valid `dive` makes it a diver (StillpointMath.parseDive; the dive box
-- only). Sorted by key so the list order doesn't depend on table iteration.
function StillpointMath.defendersFromPayload(
	defs: unknown,
	side: number,
	gameT: number,
	gravity: Gravity
): { Defender }
	local list: { Defender } = {}
	if type(defs) ~= "table" then
		return list
	end
	local keys = {}
	for k in defs :: { [any]: unknown } do
		table.insert(keys, tostring(k))
	end
	table.sort(keys)
	local byKey: { [string]: unknown } = {}
	for k, v in defs :: { [any]: unknown } do
		byKey[tostring(k)] = v
	end
	for _, key in keys do
		local e = byKey[key]
		if type(e) ~= "table" then
			continue
		end
		local t = e :: { [any]: unknown }
		if typeof(t.pos) ~= "Vector3" or typeof(t.vel) ~= "Vector3" then
			continue
		end
		local pos = t.pos :: Vector3
		local vel = t.vel :: Vector3
		local facing = if typeof(t.facing) == "Vector3" then TouchMath.flatUnit(t.facing :: Vector3) else nil
		local root = CFrame.lookAt(pos, pos + (facing or Vector3.new(side, 0, 0)))
		if TouchMath.blockerSide(root) == side then
			continue
		end
		local airborne = t.airborne == true
		local standY = if type(t.standY) == "number" and t.standY == t.standY
			then t.standY :: number
			else StillpointMath.DEFAULT_STAND_Y
		-- T-104 part 2: a gliding bot blocker's lean (exactly -1 / 1, else upright) and steer (parseSteer)
		local lean = if t.lean == -1 or t.lean == 1 then t.lean :: number else nil
		local steer = if airborne then StillpointMath.parseSteer(t.steer) else nil
		local dive = StillpointMath.parseDive(t.dive, gameT) -- T-092
		-- T-241: a running jump floats with its own cut
		local run = t.run == true and gravity.rw ~= nil and gravity.rc ~= nil
		table.insert(list, {
			root = root,
			block = t.block == true,
			receive = not airborne,
			hitboxMult = StillpointMath.zoneHitboxMult(t.zoneUntil, gameT),
			motion = if airborne and (vel.Magnitude > 1e-3 or steer ~= nil)
				then {
					vel = vel,
					g = gravity.g,
					w = if run then gravity.rw :: number else gravity.w,
					c = if run then gravity.rc :: number else gravity.c,
					floorY = standY,
					steer = steer,
					accel = if steer then Tune.get("Bot.AirAccel") else nil,
				}
				else nil,
			lean = lean,
			dive = dive,
		})
	end
	return list
end

-- R-041 client pick state: "idle" (a click may send), "waiting" (sent at sentAt, no answer yet), "accepted" (done, no
-- more sends). A reject -> idle again; no answer within `timeout` (Ball.PredictionTimeout) -> a click may send again.
-- `interval` (Stillpoint.PickInterval) keeps a quick re-send after a reject inside the server's rate limit.
export type PickState = { phase: string, sentAt: number? }

function StillpointMath.newPickState(): PickState
	return { phase = "idle", sentAt = nil }
end

function StillpointMath.canSendPick(s: PickState, now: number, timeout: number, interval: number): boolean
	if s.phase == "accepted" then
		return false
	end
	local sentAt = s.sentAt
	if s.phase == "waiting" then
		return sentAt ~= nil and now - sentAt >= timeout
	end
	return sentAt == nil or now - sentAt >= interval
end

function StillpointMath.pickSent(s: PickState, now: number)
	s.phase = "waiting"
	s.sentAt = now
end

-- The server's answer (TechniqueResult kind = "pick"). Once accepted nothing changes it.
function StillpointMath.pickAnswered(s: PickState, ok: boolean)
	if s.phase ~= "accepted" then
		s.phase = if ok then "accepted" else "idle"
	end
end

-- Untrusted pick target: "malformed" (not a finite Vector3) or "out_of_court" (not inside the opponent's court of a
-- hitter on `side`); nil = fine.
function StillpointMath.pickTargetReason(target: unknown, side: number): string?
	if typeof(target) ~= "Vector3" then
		return "malformed"
	end
	local v = target :: Vector3
	for _, c in { v.X, v.Y, v.Z } do
		if c ~= c or c == math.huge or c == -math.huge then
			return "malformed"
		end
	end
	if v.X * side >= 0 or not Court.isIn(v) then
		return "out_of_court"
	end
	return nil
end

-- R-042 Fix 3: the server's spike target for an untrusted pick: the centre of the map cell it falls in
-- (snapToCell), so the spike lands on the coloured cell whatever point the client sent. Returns (centre, nil) or
-- (nil, reason): pickTargetReason's, or "out_of_court" when the point is in the court but not in a drawn-grid cell.
function StillpointMath.pickTarget(target: unknown, side: number, cellSize: number): (Vector3?, string?)
	local reason = StillpointMath.pickTargetReason(target, side)
	if reason then
		return nil, reason
	end
	local centre = StillpointMath.snapToCell(target :: Vector3, side, cellSize)
	if not centre then
		return nil, "out_of_court"
	end
	return centre, nil
end

-- T-268 K3: how long past the pick deadline (untilT) the server still takes the hitter's pick and holds the clock: the
-- hitter's uplink, the larger of the press's measured rewind `shift` (TechniqueMath.freezeShift's d) and the
-- connection's one-way delay estimate (`delay`, RootReportService:Delay; nil = none), capped at `maxRewind`. A click
-- made before the countdown ends arrives by untilT + its uplink. Non-finite / negative inputs count as 0 (a NaN shift
-- never widens the window); +inf is capped.
function StillpointMath.pickGrace(shift: number, delay: number?, maxRewind: number): number
	local s = if shift == shift then shift else 0
	local d = if delay and delay == delay then delay else 0
	local cap = if maxRewind == maxRewind then math.max(maxRewind, 0) else 0
	return math.clamp(math.max(s, d, 0), 0, cap)
end

-- R-246: the untrusted pick stamp (`clientTime`, the client's real server time at the click) -> the real time the
-- freeze ends at and the deadline is judged on: clamped to [max(freezeStart, realNow - maxRewind), realNow]; nil when
-- missing / not a finite number (today's receipt behaviour).
function StillpointMath.pickStamp(
	raw: unknown,
	freezeStart: number,
	realNow: number,
	maxRewind: number
): number?
	if type(raw) ~= "number" or raw ~= raw or raw == math.huge or raw == -math.huge then
		return nil
	end
	local lo = math.min(math.max(freezeStart, realNow - maxRewind), realNow)
	return math.clamp(raw, lo, realNow)
end

-- R-246 item 5 (client): a click at / after the countdown's end (untilT, real) is not sent.
function StillpointMath.clickTooLate(realNow: number, untilT: number): boolean
	return realNow >= untilT
end

-- First failing pick check, nil = accept. Order: not_frozen, wrong_player, late (realNow >= untilT + grace, or R-246:
-- the stamped click at / after untilT), the target reason, no_path.
function StillpointMath.pickReason(f: PickFacts): string?
	if not f.frozen then
		return "not_frozen"
	end
	if not f.isHitter then
		return "wrong_player"
	end
	if f.realNow >= f.untilT + (f.grace or 0) or (f.stamp ~= nil and f.stamp >= f.untilT) then
		return "late"
	end
	if f.targetReason then
		return f.targetReason
	end
	if not f.hasPath then
		return "no_path"
	end
	return nil
end

-- Run-length merge of drawn cells into tiles: per X column, consecutive cells of the same colour become one tile.
-- Returns { { centre: Vector3, sizeZ: number, covered: boolean } } (tile X size = cellSize).
function StillpointMath.mergeTiles(
	cells: { Cell },
	cellSize: number
): { { centre: Vector3, sizeZ: number, covered: boolean } }
	local columns: { [number]: { Cell } } = {}
	local keys = {}
	for _, c in cells do
		local key = math.floor(c.pos.X / cellSize + 0.5)
		if not columns[key] then
			columns[key] = {}
			table.insert(keys, key)
		end
		table.insert(columns[key], c)
	end
	table.sort(keys)
	local tiles = {}
	for _, key in keys do
		local col = columns[key]
		table.sort(col, function(a: Cell, b: Cell): boolean
			return a.pos.Z < b.pos.Z
		end)
		local runStart, runEnd, runCovered = col[1].pos, col[1].pos, col[1].covered
		local function flush()
			table.insert(tiles, {
				centre = Vector3.new(runStart.X, 0, (runStart.Z + runEnd.Z) / 2),
				sizeZ = runEnd.Z - runStart.Z + cellSize,
				covered = runCovered,
			})
		end
		for n = 2, #col do
			local c = col[n]
			if c.covered == runCovered and math.abs(c.pos.Z - runEnd.Z - cellSize) < 1e-6 then
				runEnd = c.pos
			else
				flush()
				runStart, runEnd, runCovered = c.pos, c.pos, c.covered
			end
		end
		flush()
	end
	return tiles
end

-- T-082: a bot's Stillpoint pick on the coverage map it built (StillpointMath.coverage, the same map the client
-- draws). T-083 (3:28 AM note): an open (red) cell whose path is known (coverage sets `traj` / `flight`) is scored by
-- **intercept time**, the model of the attack cells and ball calling: BotTeam.pathMargin of its path against the
-- defenders sprinting (Movement.SprintSpeed) after READ_DELAY, an airborne one only once it lands. Seconds; positive
-- = no defender gets under the path in time. A cell without a path (hand-built maps) falls back to the T-082 flat
-- distance from its centre to the nearest covered cell or defender root (studs, math.huge with neither). A covered
-- cell's margin is 0.
--   difficulty >= 1: the open cell with the largest margin. By time: every open cell within Bot.StillpointPickTie s
--     of the best is a candidate and rand() draws one (map order), so an open court isn't always the same corner. By
--     distance: the first best in map order. A map with no open cell gives the first covered one.
--   lower: an open cell at random with probability `redChance`, else a covered one at random (T-081's 70 / 30); when
--     one colour is empty the other is used.
-- `rand()` returns [0, 1). nil when the map is empty. `yield` (R-182, optional) runs before each open cell's score at
-- difficulty >= 1 (the heavy loop: ~0.035 ms a cell, ~70 ms a map); it changes nothing in the result.
export type BotPick = { pos: Vector3, covered: boolean, margin: number, byTime: boolean? }

-- The defenders' read delay: the on-file human reaction (the Reaction in Config.Bot.HumanLimitValues; a test keeps them equal).
-- T-116 left it at 0.12: the map's defenders may be humans, so the pick keeps a human's reaction for them.
StillpointMath.READ_DELAY = 0.12

local function flatDist2(a: Vector3, b: Vector3): number
	local dx, dz = a.X - b.X, a.Z - b.Z
	return dx * dx + dz * dz
end

function StillpointMath.cellMargin(pos: Vector3, covered: { Cell }, defenders: { Defender }): number
	local best = math.huge
	for _, c in covered do
		best = math.min(best, flatDist2(pos, c.pos))
	end
	for _, d in defenders do
		best = math.min(best, flatDist2(pos, d.root.Position))
	end
	return if best == math.huge then best else math.sqrt(best)
end

-- The map's defenders as BotTeam.pathMargin runners: from the frozen root, sprinting after READ_DELAY; an airborne
-- one (motion) can't run before it lands (JumpMath.timeToLand with its own gravity).
function StillpointMath.interceptDefenders(defenders: { Defender }): { BotTeam.Defender }
	local out: { BotTeam.Defender } = {}
	local speed = Tune.get("Movement.SprintSpeed")
	for _, d in defenders do
		local delay = StillpointMath.READ_DELAY
		local m = d.motion
		if m then
			delay += JumpMath.timeToLand(math.max(d.root.Position.Y - m.floorY, 0), m.vel.Y, m.g, m.w, m.c)
		end
		table.insert(out, { pos = d.root.Position, speed = speed, delay = delay })
	end
	return out
end

-- Intercept-time margin (s) of a cell's path; nil when the cell has no path.
function StillpointMath.cellTimeMargin(c: Cell, runners: { BotTeam.Defender }): number?
	local traj, flight = c.traj, c.flight
	if not traj or not flight then
		return nil
	end
	return BotTeam.pathMargin(traj, flight, runners)
end

function StillpointMath.botPick(
	cells: { Cell },
	defenders: { Defender },
	difficulty: number,
	rand: () -> number,
	redChance: number,
	yield: (() -> ())? -- R-182: called before each open cell is scored at max difficulty (the server paces it; no rand draw there)
): BotPick?
	local open: { Cell }, covered: { Cell } = {}, {}
	for _, c in cells do
		table.insert(if c.covered then covered else open, c)
	end
	local function pickFrom<T>(list: { T }): T
		return list[math.clamp(math.floor(rand() * #list) + 1, 1, #list)]
	end
	local runners = StillpointMath.interceptDefenders(defenders)
	local function result(c: Cell): BotPick
		if c.covered then
			return { pos = c.pos, covered = true, margin = 0 }
		end
		local tm = StillpointMath.cellTimeMargin(c, runners)
		if tm then
			return { pos = c.pos, covered = false, margin = tm, byTime = true }
		end
		return { pos = c.pos, covered = false, margin = StillpointMath.cellMargin(c.pos, covered, defenders) }
	end
	if #open == 0 and #covered == 0 then
		return nil
	end
	if difficulty >= 1 then
		if #open == 0 then
			return result(covered[1])
		end
		local scored: { BotPick } = {}
		local top: BotPick? = nil
		for _, c in open do
			if yield then
				yield()
			end
			local r = result(c)
			table.insert(scored, r)
			if top == nil or r.margin > (top :: BotPick).margin then
				top = r
			end
		end
		local best = top :: BotPick
		if not best.byTime or best.margin == math.huge then
			return best
		end
		local tie = Tune.get("Bot.StillpointPickTie")
		local near: { BotPick } = {}
		for _, r in scored do
			if r.byTime and r.margin >= best.margin - tie then
				table.insert(near, r)
			end
		end
		return pickFrom(near)
	end
	local wantOpen = rand() < redChance
	if (wantOpen and #open > 0) or #covered == 0 then
		return result(pickFrom(open))
	end
	return result(pickFrom(covered))
end

return StillpointMath
