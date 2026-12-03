--!strict
-- T-135 (human 8:05 PM PST Nov 30): the pure half of the owner's Ball Physics editor. No Instance / `game` access.
--
-- * sliders(mode): the plain-language sliders of a mode (Spike / Set / Receive). Each one is a multiplier of the Config
--   defaults of the Tune paths it moves (`paths`); its value is read back from the first path (`primary`). Setting a
--   slider to x sets every one of its paths to default x x, so a slider that moves two paths (Speed = Min + Max) keeps
--   their ratio. Its range is [Config.BallPhysicsEditor.SliderMin, SliderMax] cut to every path's TuneList range.
--   The model has one linear air drag per touch kind (Trajectory, T-016): that one number both slows the ball ("float")
--   and bends the path down late ("curve"), so the spec's "Float / Drag" and "Curve" are one slider here ("Curve");
--   see Q-074. A mode only gets the sliders its touch has numbers for: the spike flies along the aim (no Arc /
--   Distance), the player's charged set leaves along the look at a speed (no Arc / Distance either), the receive is
--   solved to a height and a distance (no Speed).
-- * read(mode, get?) / changes(mode, key, value, get?): slider values from the live Tune values, and the Tune.set calls
--   (in an order that never trips a TuneList pair's clamp) that put a slider at a value.
-- * advanced(mode): every TuneList entry behind the mode (its group + BallFeel.<Mode>.*), with real names and ranges.
-- * aim(yaw, pitch) / contact(mode) / demoShot(mode, yaw, pitch, charge?): the demo player's touch, built by the same
--   TouchMath builders the server and the predicting client use (power 1, no random error), from the mode's contact
--   point (side A, hitting toward +X). Positive yaw turns toward -Z (TouchMath.rotateYaw), positive pitch looks up.
-- * flight(traj) / positionAt(flight, t) / path(flight, n): the ball's whole flight after the touch, chained exactly like
--   BallService (net hit -> netBounce, tape -> tapeDeflect, antenna -> dropAt) until the landing, and the drawn line.
-- * exportText(lines): the editor's Export: only the lines of Tune.exportLines that belong to one of the three modes
--   (tools/tune_apply parses it).
-- * T-143 (human 11:10 AM PST Dec 1: "drag the ball as well and adjust the physics that way"): the handles' solvers.
--   alongDistance / peakOf: what a handle shows (the landing's distance along the aim from the contact, the first
--   path's highest point). solveLanding: the landing handle; sideways = the demo yaw only, along the aim = the mode's
--   Speed multiplier (Receive: Distance) so the shot lands at the dropped spot. solvePeakAndLanding: the peak handle;
--   Receive = Arc (apex) + Distance (landing), two independent physics values. Spike / Set: for one launch pitch the
--   drawn path's shape depends only on speed^2 / gravity (drag bends it a little), so Speed + Drop cannot move the peak
--   while the landing stays (Q-090): the peak handle moves the demo pitch and the Speed is re-solved for the landing.
--   aimFromDrag: the ball handle -> demo yaw / pitch (no Tune change). Every solve evaluates the real flight with the
--   rounded values Tune would store (Tune.withOverrides over the live values), clamps to the slider's range, and says
--   `reached = false` (the panel shows "max") when the target is out of reach: the nearest reachable value is used.
-- * T-150 (human 6:40 PM PST Dec 1): one global ball speed. Every mode's first slider is BallSpeed (Ball.TimeScale,
--   global: Reset mode leaves it); each touch's own launch slider is Power (was Spike / Set Speed, Receive Distance).
--   solveTime, the time handle: the global ball speed (all three touches' flight times x the same factor, landings
--   unchanged). solveArc / the Receive peak: Arc with Drop re-solved so the flight time stays. Export: the global
--   speed once, then each touch.

local BallSim = require("./BallSim")
local Config = require("./Config")
local TouchMath = require("./TouchMath")
local Trajectory = require("./Trajectory")
local Tune = require("./Tune")
local TuneList = require("./TuneList")

type Trajectory = Trajectory.Trajectory

export type Mode = "Spike" | "Set" | "Receive"

export type Slider = {
	key: string,
	label: string,
	hint: string,
	paths: { string },
	primary: string,
	min: number,
	max: number,
	global: boolean, -- T-150: the one global ball speed (every mode shows it; Reset mode leaves it)
}

export type Change = { path: string, value: number }

export type Segment = { traj: Trajectory, startTime: number, endTime: number }

export type Flight = {
	segments: { Segment },
	landTime: number,
	landPos: Vector3,
	events: { string }, -- "net" / "tape" / "antenna", in order
}

local BallPhysicsEdit = {}

local MODES: { Mode } = { "Spike", "Set", "Receive" }
BallPhysicsEdit.MODES = table.freeze(table.clone(MODES)) :: { Mode }

local MAX_SEGMENTS = 8 -- a flight never chains more than this many paths (a net bounce, a tape, a drop ...)

type SliderSpec = { key: string, label: string, hint: string, paths: { string }, global: boolean? }

-- T-150 (human 6:40 PM PST Dec 1: "the speed of the ball should be the same across receive, spike and set; it's just
-- that they manipulate the ball with different levels of power"): every mode's first slider is the ONE global ball
-- speed (Ball.TimeScale, T-140: the same paths, flown faster or slower); a change there moves all three touches. Each
-- touch's own launch slider is its Power (was Spike / Set "Speed", Receive "Distance"): that touch only.
local BALL_SPEED: SliderSpec = {
	key = "BallSpeed",
	label = "Ball speed",
	hint = "How fast the ball moves: affects Spike, Set and Receive",
	paths = { "Ball.TimeScale" },
	global = true,
}

local SPECS: { [Mode]: { SliderSpec } } = {
	Spike = {
		BALL_SPEED,
		{
			key = "Power",
			label = "Power",
			hint = "How hard the spike hits the ball (Spike only)",
			paths = { "Spike.MaxSpeed", "Spike.MinSpeed" },
		},
		{
			key = "Drop",
			label = "Drop",
			hint = "How fast it falls",
			paths = { "BallFeel.Spike.GravityScale" },
		},
		{
			key = "Curve",
			label = "Curve (air drag)",
			hint = "Slows it down and bends it down late",
			paths = { "BallFeel.Spike.Drag" },
		},
	},
	Set = {
		BALL_SPEED,
		{
			key = "Power",
			label = "Power",
			hint = "How hard the set pushes the ball (Set only)",
			paths = { "Set.MaxSpeed", "Set.MinSpeed" },
		},
		{ key = "Drop", label = "Drop", hint = "How fast it falls", paths = { "BallFeel.Set.GravityScale" } },
		{
			key = "Curve",
			label = "Curve (air drag)",
			hint = "Slows it down and bends it down late",
			paths = { "BallFeel.Set.Drag" },
		},
	},
	Receive = {
		BALL_SPEED,
		{
			key = "Power",
			label = "Power",
			hint = "How far the pass goes (Receive only)",
			paths = { "Receive.LongDistance", "Receive.ShortDistance" },
		},
		{
			key = "Arc",
			label = "Arc",
			hint = "How high the pass goes (same flight time)",
			paths = { "Receive.ArcHeight" },
		},
		{
			key = "Drop",
			label = "Drop",
			hint = "How fast it falls",
			paths = { "BallFeel.Receive.GravityScale" },
		},
		{
			key = "Curve",
			label = "Curve (air drag)",
			hint = "Slows it down and bends it down late",
			paths = { "BallFeel.Receive.Drag" },
		},
	},
}

local entryOf: { [string]: TuneList.Entry } = {}
for _, e in TuneList.Entries do
	entryOf[e.path] = e
end

-- pair role of a path: "low" / "high" / nil
local pairRole: { [string]: string } = {}
for _, p in TuneList.Pairs do
	pairRole[p.low] = "low"
	pairRole[p.high] = "high"
end

local function default(path: string): number
	local d = TuneList.defaultOf(path)
	assert(d ~= nil and d > 0, `BallPhysicsEdit: {path} needs a positive Config default`)
	return d
end

local function isMode(mode: unknown): boolean
	return mode == "Spike" or mode == "Set" or mode == "Receive"
end

local sliderCache: { [string]: { Slider } } = {}

function BallPhysicsEdit.sliders(mode: Mode): { Slider }
	assert(isMode(mode), `BallPhysicsEdit: unknown mode {tostring(mode)}`)
	local cached = sliderCache[mode]
	if cached then
		return cached
	end
	local cfg = Config.BallPhysicsEditor
	local out: { Slider } = {}
	for _, spec in SPECS[mode] do
		local lo, hi = cfg.SliderMin, cfg.SliderMax
		for _, path in spec.paths do
			local e = entryOf[path]
			assert(e, `BallPhysicsEdit: {path} is not in TuneList`)
			local d = default(path)
			lo = math.max(lo, e.min / d)
			hi = math.min(hi, e.max / d)
		end
		assert(lo <= 1 and hi >= 1, `BallPhysicsEdit: {spec.key} range [{lo}, {hi}] misses the default`)
		table.insert(
			out,
			table.freeze({
				key = spec.key,
				label = spec.label,
				hint = spec.hint,
				paths = table.freeze(table.clone(spec.paths)),
				primary = spec.paths[1],
				min = lo,
				max = hi,
				global = spec.global == true,
			})
		)
	end
	local frozen = table.freeze(out)
	sliderCache[mode] = frozen
	return frozen
end

function BallPhysicsEdit.slider(mode: Mode, key: string): Slider?
	for _, s in BallPhysicsEdit.sliders(mode) do
		if s.key == key then
			return s
		end
	end
	return nil
end

local function defaultGet(path: string): number
	return Tune.get(path)
end

-- Slider value = the primary path's live value / its Config default (not clamped: an Advanced edit can leave it
-- outside the slider's range; the panel clamps only what it draws).
function BallPhysicsEdit.read(mode: Mode, get: ((string) -> number)?): { [string]: number }
	local g = get or defaultGet
	local out: { [string]: number } = {}
	for _, s in BallPhysicsEdit.sliders(mode) do
		out[s.key] = g(s.primary) / default(s.primary)
	end
	return out
end

-- The Tune.set calls that put slider `key` of `mode` at `value` (clamped to the slider's range): every path to
-- default x value, rounded to 4 decimals (the Export prints %.4g). Going up, a pair's high path comes first; going down,
-- its low path, so Tune.set's pair clamp never cuts a value. Unknown key or a non-finite value -> {}.
function BallPhysicsEdit.changes(
	mode: Mode,
	key: string,
	value: number,
	get: ((string) -> number)?
): { Change }
	local s = BallPhysicsEdit.slider(mode, key)
	if not s or type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
		return {}
	end
	local g = get or defaultGet
	local v = math.clamp(value, s.min, s.max)
	local up = v >= g(s.primary) / default(s.primary)
	local first: { Change } = {}
	local rest: { Change } = {}
	for _, path in s.paths do
		local c = { path = path, value = tonumber(string.format("%.4f", default(path) * v)) :: number }
		local role = pairRole[path]
		if (up and role == "high") or (not up and role == "low") then
			table.insert(first, c)
		else
			table.insert(rest, c)
		end
	end
	for _, c in rest do
		table.insert(first, c)
	end
	return first
end

-- Every TuneList entry behind `mode`, in TuneList order: BallFeel.<Mode>.* first, then the mode's own group
-- (Spike / Set / Receive), so Advanced is exactly as customisable as the tuning menu for that touch.
-- T-154: the floor shadow's TuneList group. Every touch's ball casts it, so every mode's Advanced list ends with it (like
-- the global ball speed, Reset mode leaves it and Export lists it once, under its own comment line).
BallPhysicsEdit.SHADOW_GROUP = "Ball shadow (all touches)"

function BallPhysicsEdit.advanced(mode: Mode): { TuneList.Entry }
	assert(isMode(mode), `BallPhysicsEdit: unknown mode {tostring(mode)}`)
	local feel: { TuneList.Entry } = {}
	local own: { TuneList.Entry } = {}
	local shadow: { TuneList.Entry } = {}
	local prefix = `BallFeel.{mode}.`
	for _, e in TuneList.Entries do
		if string.sub(e.path, 1, #prefix) == prefix then
			table.insert(feel, e)
		elseif e.group == mode then
			table.insert(own, e)
		elseif e.group == BallPhysicsEdit.SHADOW_GROUP then
			table.insert(shadow, e)
		end
	end
	for _, e in own do
		table.insert(feel, e)
	end
	for _, e in shadow do
		table.insert(feel, e)
	end
	return feel
end

-- The paths the editor may change (every slider path + every Advanced path), as a set.
function BallPhysicsEdit.paths(): { [string]: boolean }
	local out: { [string]: boolean } = {}
	for _, mode in MODES do
		for _, e in BallPhysicsEdit.advanced(mode :: Mode) do
			out[e.path] = true
		end
		for _, s in BallPhysicsEdit.sliders(mode :: Mode) do
			for _, p in s.paths do
				out[p] = true
			end
		end
	end
	return out
end

-- The demo look: forward = +X (side A hits toward side B), pitched by `pitchDeg` (+ up, clamped to +-89) and turned by
-- `yawDeg` (TouchMath.rotateYaw: + toward -Z, clamped to +-89). Unit length.
function BallPhysicsEdit.aim(yawDeg: number, pitchDeg: number): Vector3
	local p = math.rad(math.clamp(pitchDeg, -89, 89))
	local yaw = math.clamp(yawDeg, -89, 89)
	return TouchMath.rotateYaw(Vector3.new(math.cos(p), math.sin(p), 0), yaw)
end

function BallPhysicsEdit.contact(mode: Mode): Vector3
	assert(isMode(mode), `BallPhysicsEdit: unknown mode {tostring(mode)}`)
	local c = (Config.BallPhysicsEditor :: any)[`{mode}Contact`]
	return Vector3.new(c.X, c.Y, c.Z)
end

-- The demo touch at t0 = 0 from the mode's contact, built by the game's own builder (power 1, error 0).
function BallPhysicsEdit.demoShot(mode: Mode, yawDeg: number, pitchDeg: number, charge: number?): Trajectory
	local contact = BallPhysicsEdit.contact(mode)
	local still = Trajectory.new(contact, Vector3.zero, 0)
	local aim = BallPhysicsEdit.aim(yawDeg, pitchDeg)
	local c = math.clamp(charge or Config.BallPhysicsEditor.DefaultCharge, 0, 1)
	local look = TouchMath.flatUnit(aim) or Vector3.xAxis
	if mode == "Spike" then
		return TouchMath.buildSpike(still, 0, aim, c, 1)
	elseif mode == "Set" then
		return TouchMath.buildSet(still, 0, look, aim, false, 1, c)
	end
	return TouchMath.buildReceive(still, 0, look, aim, c, 0, 1)
end

-- The whole flight from `traj` (its t0) to the landing, chained like BallService.
function BallPhysicsEdit.flight(traj: Trajectory): Flight
	local segments: { Segment } = {}
	local events: { string } = {}
	local cur = traj
	for _ = 1, MAX_SEGMENTS do
		local plan = BallSim.plan(cur)
		local nextTraj: Trajectory? = nil
		local cut: number? = nil
		if plan.faultTime then
			cut = plan.faultTime
			nextTraj = BallSim.dropAt(cur, plan.faultTime)
			table.insert(events, "antenna")
		elseif plan.netTime then
			cut = plan.netTime
			nextTraj = BallSim.netBounce(cur, plan.netTime)
			table.insert(events, "net")
		elseif plan.tapeTime then
			cut = plan.tapeTime
			nextTraj = BallSim.tapeDeflect(cur, plan.tapeTime)
			table.insert(events, "tape")
		end
		if cut and nextTraj then
			table.insert(segments, { traj = cur, startTime = cur.t0, endTime = cut })
			cur = nextTraj
		else
			table.insert(segments, { traj = cur, startTime = cur.t0, endTime = plan.landTime })
			return { segments = segments, landTime = plan.landTime, landPos = plan.landPos, events = events }
		end
	end
	-- Too many chained paths (never in play): end at the last one's landing.
	local plan = BallSim.plan(cur)
	table.insert(segments, { traj = cur, startTime = cur.t0, endTime = plan.landTime })
	return { segments = segments, landTime = plan.landTime, landPos = plan.landPos, events = events }
end

-- Ball centre at time t of a flight (clamped to [start, landTime]).
function BallPhysicsEdit.positionAt(f: Flight, t: number): Vector3
	local first = f.segments[1]
	local tt = math.clamp(t, first.startTime, f.landTime)
	for _, seg in f.segments do
		if tt <= seg.endTime then
			return Trajectory.positionAt(seg.traj, tt)
		end
	end
	local last = f.segments[#f.segments]
	return Trajectory.positionAt(last.traj, tt)
end

-- The drawn line: `n` (>= 2, default Config.BallPhysicsEditor.PathSamples) points evenly in time from the touch to the
-- landing, plus every segment boundary (the net / tape / antenna point) so the line bends exactly there. Sorted by time.
function BallPhysicsEdit.path(f: Flight, n: number?): { { t: number, pos: Vector3 } }
	local count = math.max(2, math.floor(n or Config.BallPhysicsEditor.PathSamples))
	local t0 = f.segments[1].startTime
	local times: { number } = {}
	for i = 0, count - 1 do
		table.insert(times, t0 + (f.landTime - t0) * i / (count - 1))
	end
	for i = 1, #f.segments - 1 do
		table.insert(times, f.segments[i].endTime)
	end
	table.sort(times)
	local out: { { t: number, pos: Vector3 } } = {}
	for _, t in times do
		table.insert(out, { t = t, pos = BallPhysicsEdit.positionAt(f, t) })
	end
	return out
end

-- The point on the drawn line at time t (linear between its points): what the owner sees.
function BallPhysicsEdit.lineAt(points: { { t: number, pos: Vector3 } }, t: number): Vector3
	if t <= points[1].t then
		return points[1].pos
	end
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		if t <= b.t then
			local span = b.t - a.t
			local u = if span > 0 then (t - a.t) / span else 1
			return a.pos:Lerp(b.pos, u)
		end
	end
	return points[#points].pos
end

-- The editor's Export: the Tune.exportLines lines ("<path> = <v> -- was <d>") whose path the editor can change. T-150:
-- the global ball speed once, first, then each touch's lines (Spike, Set, Receive; Tune's order inside), each group
-- under a "-- <name>" comment line (tools/tune_apply skips comments).
BallPhysicsEdit.GLOBAL_GROUP = "Ball speed (all touches)"

function BallPhysicsEdit.exportText(lines: { string }): { string }
	local groupOf: { [string]: string } = {}
	local order: { string } = { BallPhysicsEdit.GLOBAL_GROUP }
	for _, e in TuneList.Entries do
		if e.group == BallPhysicsEdit.SHADOW_GROUP then
			groupOf[e.path] = BallPhysicsEdit.SHADOW_GROUP
		end
	end
	for _, mode in MODES do
		local name: string = tostring(mode)
		table.insert(order, name)
		for _, s in BallPhysicsEdit.sliders(mode :: Mode) do
			for _, p in s.paths do
				groupOf[p] = if s.global then BallPhysicsEdit.GLOBAL_GROUP else name
			end
		end
		for _, e in BallPhysicsEdit.advanced(mode :: Mode) do
			groupOf[e.path] = groupOf[e.path] or name
		end
	end
	local byGroup: { [string]: { string } } = {}
	for _, line in lines do
		local path = string.match(line, "^([%w_%.]+)%s*=")
		local g = if path then groupOf[path] else nil
		if g then
			local list = byGroup[g] or {}
			byGroup[g] = list
			table.insert(list, line)
		end
	end
	table.insert(order, BallPhysicsEdit.SHADOW_GROUP)
	local out: { string } = {}
	for _, g in order do
		local list = byGroup[g]
		if list then
			table.insert(out, "-- " .. g)
			for _, line in list do
				table.insert(out, line)
			end
		end
	end
	return out
end

-- T-143 ---------------------------------------------------------------------------------------------------------

export type Shot = { yaw: number, pitch: number, charge: number }
-- A test hook: the flight of the demo shot under the current Tune layer (default: flight(demoShot(...))).
export type FlightOf = (mode: Mode, shot: Shot) -> Flight
-- holdTime (T-150): the flight time a Receive Arc change keeps (solveArc / the Receive peak); default the time now.
export type SolveOpts = { get: ((string) -> number)?, flightOf: FlightOf?, holdTime: number? }
export type Solve = {
	shot: Shot, -- the demo aim after the drag (yaw / pitch / charge)
	values: { [string]: number }, -- slider key -> multiplier the drag set
	changes: { Change }, -- the Tune.set calls (BallPhysicsEdit.changes, in order) that store those values
	reached: boolean, -- false: the target was out of reach, the nearest reachable value is used ("max")
	flight: Flight, -- the flight with the stored values
}

local function defaultFlightOf(mode: Mode, shot: Shot): Flight
	return BallPhysicsEdit.flight(BallPhysicsEdit.demoShot(mode, shot.yaw, shot.pitch, shot.charge))
end

-- The landing's horizontal distance from the contact along the aim's flat direction (yaw only).
function BallPhysicsEdit.alongDistance(mode: Mode, yawDeg: number, landPos: Vector3): number
	local c = BallPhysicsEdit.contact(mode)
	local a = BallPhysicsEdit.aim(yawDeg, 0)
	return (landPos.X - c.X) * a.X + (landPos.Z - c.Z) * a.Z
end

-- The first path's highest point (the contact itself when the shot leaves level or down).
function BallPhysicsEdit.peakOf(f: Flight): Vector3
	local seg = f.segments[1]
	local t = math.clamp(Trajectory.apexTime(seg.traj), seg.startTime, seg.endTime)
	return Trajectory.positionAt(seg.traj, t)
end

-- The Tune layer that puts each slider of `values` where it says, rounded as Tune would store it.
local function layerOf(
	mode: Mode,
	values: { [string]: number },
	get: ((string) -> number)?
): { [string]: number }
	local map: { [string]: number } = {}
	for _, s in BallPhysicsEdit.sliders(mode) do
		local v = values[s.key]
		if v then
			for _, c in BallPhysicsEdit.changes(mode, s.key, v, get) do
				map[c.path] = c.value
			end
		end
	end
	return map
end

local function flightWith(mode: Mode, shot: Shot, values: { [string]: number }, opts: SolveOpts?): Flight
	local o: SolveOpts = opts or {}
	local flightOf = o.flightOf or defaultFlightOf
	return Tune.withOverrides(layerOf(mode, values, o.get), flightOf, mode, shot)
end

-- T-143 slice 2: a secant from the current value first (a drag moves its target a little at a time, so it converges in
-- a few flights: a Spike / Set peak solve nests one solve in another and costs ~200 ms by scan, < 10 ms this way);
-- converged = within SolveTolerance of the target. nil -> the full scan below.
local function secant(
	lo: number,
	hi: number,
	near: number,
	target: number,
	measure: (number) -> number
): number?
	local cfg = Config.BallPhysicsEditor
	local x0 = math.clamp(near, lo, hi)
	local f0 = measure(x0) - target
	if math.abs(f0) <= cfg.SolveTolerance then
		return x0
	end
	local step = (hi - lo) * cfg.SecantStep
	local x1 = if x0 + step <= hi then x0 + step else x0 - step
	local f1 = measure(x1) - target
	for _ = 1, cfg.SecantIterations do
		if math.abs(f1) <= cfg.SolveTolerance then
			return x1
		end
		local den = f1 - f0
		if den == 0 or den ~= den then
			return nil
		end
		local x2 = math.clamp(x1 - f1 * (x1 - x0) / den, lo, hi)
		if x2 == x1 then
			return nil -- pinned at a range end without reaching the target
		end
		x0, f0 = x1, f1
		x1 = x2
		f1 = measure(x1) - target
	end
	return if math.abs(f1) <= cfg.SolveTolerance then x1 else nil
end

-- Root of measure(x) = target over [lo, hi]: the secant above when it converges; else `samples` evenly spaced values, the sign change nearest `near` (the
-- current value: a non-monotone measure, e.g. a slow spike caught by the net, keeps the branch the owner is on), then
-- bisection; reached only if the result is within SolveTolerance of the target. No sign change -> the sample with the smallest |measure - target|, reached = false.
local function solve1(
	lo: number,
	hi: number,
	near: number,
	target: number,
	measure: (number) -> number
): (number, boolean)
	local cfg = Config.BallPhysicsEditor
	local quick = secant(lo, hi, near, target, measure)
	if quick then
		return quick, true
	end
	local n = math.max(2, cfg.SolveSamples)
	local xs: { number } = {}
	local fs: { number } = {}
	for i = 0, n - 1 do
		local x = lo + (hi - lo) * i / (n - 1)
		table.insert(xs, x)
		table.insert(fs, measure(x) - target)
	end
	local best: number? = nil
	local bestGap = math.huge
	for i = 2, n do
		local fa, fb = fs[i - 1], fs[i]
		if fa == 0 or (fa < 0) ~= (fb < 0) then
			local gap = math.abs((xs[i - 1] + xs[i]) / 2 - near)
			if gap < bestGap then
				bestGap = gap
				best = i
			end
		end
	end
	if fs[n] == 0 then
		return xs[n], true
	end
	if best == nil then
		local bi, bf = 1, math.huge
		for i = 1, n do
			if math.abs(fs[i]) < bf then
				bi, bf = i, math.abs(fs[i])
			end
		end
		return xs[bi], false
	end
	local a, b = xs[best - 1], xs[best]
	local fa = fs[best - 1]
	if fa == 0 then
		return a, true
	end
	for _ = 1, cfg.SolveIterations do
		local m = (a + b) / 2
		local fm = measure(m) - target
		if fm == 0 then
			return m, true
		end
		if (fm < 0) == (fa < 0) then
			a, fa = m, fm
		else
			b = m
		end
	end
	-- A sign change across a jump (the net catching a slower shot) bisects onto the jump, not onto the target.
	local x = (a + b) / 2
	return x, math.abs(measure(x) - target) <= cfg.SolveTolerance
end

local function landingKey(_mode: Mode): string
	return "Power" -- T-150: every touch's own launch slider
end

local function finish(
	mode: Mode,
	shot: Shot,
	values: { [string]: number },
	reached: boolean,
	opts: SolveOpts?
): Solve
	local o: SolveOpts = opts or {}
	local changes: { Change } = {}
	for _, s in BallPhysicsEdit.sliders(mode) do
		local v = values[s.key]
		if v then
			for _, c in BallPhysicsEdit.changes(mode, s.key, v, o.get) do
				table.insert(changes, c)
			end
		end
	end
	return {
		shot = shot,
		values = values,
		changes = changes,
		reached = reached,
		flight = flightWith(mode, shot, values, opts),
	}
end

-- (yaw toward `target`'s floor point, clamped to YawRange; false when the clamp cut it)
local function yawToward(mode: Mode, target: Vector3, fallback: number): (number, boolean)
	local c = BallPhysicsEdit.contact(mode)
	local dx, dz = target.X - c.X, target.Z - c.Z
	if dx * dx + dz * dz < 1e-12 then
		return fallback, true
	end
	local r = Config.BallPhysicsEditor.YawRange
	local raw = math.deg(math.atan2(-dz, dx))
	local yaw = math.clamp(raw, -r, r)
	return yaw, yaw == raw
end

-- Power multiplier (T-150; was Speed / Receive Distance), already at `shot`, that lands the demo `along` studs from the contact.
local function solveAlong(
	mode: Mode,
	shot: Shot,
	along: number,
	extra: { [string]: number },
	opts: SolveOpts?
)
	local s = BallPhysicsEdit.slider(mode, landingKey(mode)) :: Slider
	local current = BallPhysicsEdit.read(mode, if opts then opts.get else nil)[s.key]
	local function values(x: number): { [string]: number }
		local v = table.clone(extra)
		v[s.key] = x
		return v
	end
	local x, ok = solve1(s.min, s.max, current, along, function(m: number): number
		return BallPhysicsEdit.alongDistance(mode, shot.yaw, flightWith(mode, shot, values(m), opts).landPos)
	end)
	return values(x), ok
end

-- The landing handle dropped at `target` (a floor point): yaw turns toward it (demo only, clamped to YawRange), the
-- mode's Power multiplier is solved so the demo lands at its distance along that aim.
function BallPhysicsEdit.solveLanding(mode: Mode, shot: Shot, target: Vector3, opts: SolveOpts?): Solve
	local yaw, inYaw = yawToward(mode, target, shot.yaw)
	local aimed: Shot = { yaw = yaw, pitch = shot.pitch, charge = shot.charge }
	local along = BallPhysicsEdit.alongDistance(mode, aimed.yaw, target)
	local values, ok = solveAlong(mode, aimed, along, {}, opts)
	return finish(mode, aimed, values, ok and inYaw, opts)
end

local function spanOf(f: Flight): number
	return f.landTime - f.segments[1].startTime
end

-- The flight time a Receive arc change holds: opts.holdTime (the time when the drag / slider press began) or the
-- demo's flight time under the current values.
local function holdTimeOf(mode: Mode, shot: Shot, opts: SolveOpts?): number
	local h = if opts then opts.holdTime else nil
	if h and h > 0 and h ~= math.huge then
		return h
	end
	return spanOf(flightWith(mode, shot, {}, opts))
end

-- T-150: the Drop multiplier that flies the Receive at Arc `arc` in `hold` s (a higher arc falls faster to arrive on
-- time). Returns (drop, reached).
local function dropFor(mode: Mode, shot: Shot, arc: number, hold: number, opts: SolveOpts?): (number, boolean)
	local drop = BallPhysicsEdit.slider(mode, "Drop") :: Slider
	local now = BallPhysicsEdit.read(mode, if opts then opts.get else nil).Drop
	return solve1(drop.min, drop.max, now, hold, function(x: number): number
		return spanOf(flightWith(mode, shot, { Arc = arc, Drop = x }, opts))
	end)
end

-- T-150 (human: "when I adjust the arc for the ball the ball itself slows down"): the Receive's Arc slider. Arc at
-- `arc` (clamped to its slider; non-finite -> x1) with Drop re-solved so the flight time stays `opts.holdTime`
-- (default: the time now); the landing never moves (the receive aims at a distance). `reached` = false when Drop's
-- range can't hold the time (the nearest Drop is used). Spike / Set have no Arc.
function BallPhysicsEdit.solveArc(mode: Mode, shot: Shot, arc: number, opts: SolveOpts?): Solve
	assert(mode == "Receive", "BallPhysicsEdit.solveArc: only the Receive has an Arc")
	local s = BallPhysicsEdit.slider(mode, "Arc") :: Slider
	local a = if arc == arc and math.abs(arc) ~= math.huge then math.clamp(arc, s.min, s.max) else 1
	local hold = holdTimeOf(mode, shot, opts)
	local d, ok = dropFor(mode, shot, a, hold, opts)
	return finish(mode, shot, { Arc = a, Drop = d }, ok, opts)
end

-- The peak handle dragged to height `apexY` while the landing stays `along` studs out along the current yaw.
-- Receive (T-150): Arc for the apex, Drop for the flight time held (as solveArc), then Power for the landing (neither
-- Arc nor Drop moves the receive's landing: it is solved to a distance; Power never moves its time: the time comes
-- from the arc). Spike / Set (Q-090): the demo pitch in [PeakPitchMin, PeakPitchMax] for the apex, with the Power
-- re-solved for the landing at every pitch tried.
function BallPhysicsEdit.solvePeakAndLanding(
	mode: Mode,
	shot: Shot,
	along: number,
	apexY: number,
	opts: SolveOpts?
): Solve
	if mode == "Receive" then
		local arc = BallPhysicsEdit.slider(mode, "Arc") :: Slider
		local current = BallPhysicsEdit.read(mode, if opts then opts.get else nil).Arc
		local hold = holdTimeOf(mode, shot, opts)
		local a, okA = solve1(arc.min, arc.max, current, apexY, function(x: number): number
			return BallPhysicsEdit.peakOf(flightWith(mode, shot, { Arc = x }, opts)).Y
		end)
		local d, okT = dropFor(mode, shot, a, hold, opts)
		local values, okD = solveAlong(mode, shot, along, { Arc = a, Drop = d }, opts)
		return finish(mode, shot, values, okA and okT and okD, opts)
	end
	local cfg = Config.BallPhysicsEditor
	local function at(p: number): (Shot, { [string]: number }, boolean)
		local s: Shot = { yaw = shot.yaw, pitch = p, charge = shot.charge }
		local values, ok = solveAlong(mode, s, along, {}, opts)
		return s, values, ok
	end
	local p, okP = solve1(cfg.PeakPitchMin, cfg.PeakPitchMax, shot.pitch, apexY, function(x: number): number
		local s, values = at(x)
		return BallPhysicsEdit.peakOf(flightWith(mode, s, values, opts)).Y
	end)
	local s, values, okL = at(p)
	return finish(mode, s, values, okP and okL, opts)
end

-- T-150 (was A-135's per-mode Speed x k + Drop x k^2): the time handle drives the ONE global ball speed
-- (Ball.TimeScale, the BallSpeed slider) in every mode, solved so the demo lands `landTime` s after the touch. T-140:
-- every path is the same at t / s, so all three touches' flight times change by the same factor, landings unchanged.
-- The first guess (current x span / landTime) is exact up to Tune's rounding; solve1's secant / scan does the rest.
function BallPhysicsEdit.solveTime(mode: Mode, shot: Shot, landTime: number, opts: SolveOpts?): Solve
	local get = if opts then opts.get else nil
	local speed = BallPhysicsEdit.slider(mode, "BallSpeed") :: Slider
	local now = BallPhysicsEdit.read(mode, get).BallSpeed
	local span = spanOf(flightWith(mode, shot, {}, opts))
	local guess = if landTime > 0 and landTime ~= math.huge and span > 0 then now * span / landTime else now
	local x, ok = solve1(speed.min, speed.max, guess, landTime, function(v: number): number
		return spanOf(flightWith(mode, shot, { BallSpeed = v }, opts))
	end)
	return finish(mode, shot, { BallSpeed = x }, ok, opts)
end

-- The ball handle dragged to `point` (on a sphere around the contact): the demo launch direction through it, clamped
-- to the aim bars' ranges (YawRange, PitchDown, PitchUp). No Tune change. Returns (yaw, pitch) in degrees.
function BallPhysicsEdit.aimFromDrag(
	mode: Mode,
	point: Vector3,
	fallbackYaw: number,
	fallbackPitch: number
): (number, number)
	local d = point - BallPhysicsEdit.contact(mode)
	local m = d.Magnitude
	if not (m > 1e-6) or m ~= m or m == math.huge then
		return fallbackYaw, fallbackPitch
	end
	local cfg = Config.BallPhysicsEditor
	local flat = math.sqrt(d.X * d.X + d.Z * d.Z)
	local yaw = if flat > 1e-9 then math.deg(math.atan2(-d.Z, d.X)) else fallbackYaw
	local pitch = math.deg(math.atan2(d.Y, flat))
	return math.clamp(yaw, -cfg.YawRange, cfg.YawRange), math.clamp(pitch, -cfg.PitchDown, cfg.PitchUp)
end

-- The paths Reset mode puts back to their defaults: every path `mode`'s sliders (but the global ball speed, T-150)
-- and Advanced list touch.
function BallPhysicsEdit.resetPaths(mode: Mode): { string }
	local seen: { [string]: boolean } = {}
	local out: { string } = {}
	local function add(p: string)
		if not seen[p] then
			seen[p] = true
			table.insert(out, p)
		end
	end
	for _, s in BallPhysicsEdit.sliders(mode) do
		if not s.global then -- T-150: the global ball speed is everyone's; "Reset ball speed" puts it back
			for _, p in s.paths do
				add(p)
			end
		end
	end
	for _, e in BallPhysicsEdit.advanced(mode) do
		if e.group ~= BallPhysicsEdit.SHADOW_GROUP then -- T-154: the shadow is every touch's, like the ball speed
			add(e.path)
		end
	end
	return out
end

return BallPhysicsEdit
