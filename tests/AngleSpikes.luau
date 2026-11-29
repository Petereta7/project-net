--!strict
-- T-110 part B: angular-velocity spike detector (pure; used by tests/AngleSpikes.spec.luau and tools/angle_spikes.luau).
-- Catches the noise a per-frame pose estimate leaves in measured joint angles (MediaPipe on the human's clips), and the
-- "popping between keys" of the game's own timelines, so a noisy frame can't quietly become an animation target.
--
-- Input = per-frame joint-angle series, the format of docs/analysis/dive-pancake-angles-2026-11-28.json:
--   { fps, segments = { <name> = { { t = s, <joint> = deg, ..., vis<Joint> = { L, R } | number }, ... } } }
-- Every numeric field except `t` is a joint angle (degrees). A `vis<Name>` field is the landmark visibility of the joints
-- whose name starts with <name> (case-insensitive): an array is { left, right } (joint names ending in L / R, or starting
-- Left / Right), a number covers both.
--
-- Per joint, frame i (ω_i = Δθ / Δt into frame i from frame i − 1; Δt = 1 / fps for adjacent frames, the real gap when
-- the estimator dropped one):
--   0. angles are unwrapped across ±180° first (a 179 -> -179 step is +2°, not -358°);
--   1. spike:        |ω_i| > max(FLOOR, K × median |ω_j| over the ±WINDOW surrounding frames, j ≠ i);
--   2. out_and_back: |ω_i| and |ω_i+1| > FLOOR with opposite signs, and |θ_i+1 − θ_i−1| < OUT_BACK × |θ_i − θ_i−1|;
--   3. lr_swap per limb pair (legs = hip + knee, arms = shoulder + elbow): the frame-to-frame change with frame i's L / R
--      labels swapped is < SWAP_RATIO × the unswapped change, and the unswapped change is > SWAP_MIN degrees;
--   4. low_visibility: a vis field < VIS_MIN;
--   5. measured input only (opts.measured): physiological_cap, |ω_i| above a per-joint sanity ceiling (CAPS). Game
--      timelines are deliberately faster than life (the dive is 1.54 s -> 0.32 s), so they get only 1–3.

local AngleSpikes = {}

AngleSpikes.FLOOR = 300 -- deg/s: below this nothing is a spike, whatever the neighbours do
AngleSpikes.K = 6 -- × the local median speed
AngleSpikes.WINDOW = 5 -- frames each side for the local median
AngleSpikes.OUT_BACK = 0.3 -- out-and-back: the net change over the two frames is < this × the first step
AngleSpikes.SWAP_RATIO = 0.5
AngleSpikes.SWAP_MIN = 40 -- degrees (summed over the pair's joints, both sides)
AngleSpikes.VIS_MIN = 0.5

-- Measured input only: sanity ceilings (deg/s) on the sagittal angles the reference measures. They sit above the fastest
-- recorded human values for each joint, so only an estimator error crosses them (sources in the T-110 STATUS entry):
-- knee extension in a soccer kick ~1700–2000 (Nunome 2002), hip flexion in a kick ~800–1000 (Nunome 2002, Lees 2010),
-- elbow extension in a pitch ~2300–2500 (Fleisig 1995), shoulder flexion / elevation ~1500–2000 in overhead strikes
-- (Escamilla 2009; internal rotation is faster but isn't a sagittal angle), trunk pitch ~1000 (Fleisig 1996 trunk
-- angular velocities ~1000–1200 in rotation, less in flexion).
AngleSpikes.CAPS = {
	knee = 2500,
	hip = 1500,
	elb = 3000,
	sho = 2500,
	pitch = 1200,
}

export type Row = { [string]: any }
export type Input = { fps: number, segments: { [string]: { Row } } }
export type Flag = { segment: string, t: number, joint: string, omega: number, reason: string }
export type Pair = { name: string, L: { string }, R: { string } }
export type Window = { segment: string, t0: number, t1: number, name: string? }
export type Opts = {
	measured: boolean?,
	unwrap: boolean?, -- default true (false = the mutation: no unwrapping)
	K: number?,
	floor: number?,
	pairs: { Pair }?,
}

-- Limb pairs of the reference format (MediaPipe labels).
AngleSpikes.MEASURED_PAIRS = {
	{ name = "legs", L = { "hipL", "kneeL" }, R = { "hipR", "kneeR" } },
	{ name = "arms", L = { "shoL", "elbL" }, R = { "shoR", "elbR" } },
} :: { Pair }

-- Limb pairs of a game timeline sampled by joint axis ("LeftHip.pitch", see tools/angle_spikes).
AngleSpikes.GAME_PAIRS = {
	{ name = "legs", L = { "LeftHip.pitch", "LeftKnee.pitch" }, R = { "RightHip.pitch", "RightKnee.pitch" } },
	{
		name = "arms",
		L = { "LeftShoulder.pitch", "LeftElbow.pitch" },
		R = { "RightShoulder.pitch", "RightElbow.pitch" },
	},
} :: { Pair }

-- Unwrap a degree series across ±180 (each step taken as the shortest turn). `nil` entries are kept as nil and skipped.
function AngleSpikes.unwrap(values: { number? }, n: number): { number? }
	local out: { number? } = table.create(n)
	local prevRaw: number? = nil
	local prevOut: number? = nil
	for i = 1, n do
		local v = values[i]
		if v == nil then
			out[i] = nil
			continue
		end
		if prevRaw == nil or prevOut == nil then
			out[i] = v
		else
			local d = (v - prevRaw + 180) % 360 - 180
			out[i] = prevOut + d
		end
		prevRaw = v
		prevOut = out[i]
	end
	return out
end

local function median(xs: { number }): number
	local n = #xs
	if n == 0 then
		return 0
	end
	table.sort(xs)
	if n % 2 == 1 then
		return xs[(n + 1) // 2]
	end
	return 0.5 * (xs[n // 2] + xs[n // 2 + 1])
end
AngleSpikes.median = median

-- Every joint field of a segment (numeric, not `t`, not `vis*`), sorted for a stable report.
function AngleSpikes.jointsOf(rows: { Row }): { string }
	local seen: { [string]: boolean } = {}
	local out: { string } = {}
	for _, r in rows do
		for k, v in r do
			if type(k) == "string" and k ~= "t" and type(v) == "number" and string.sub(k, 1, 3) ~= "vis" then
				if not seen[k] then
					seen[k] = true
					table.insert(out, k)
				end
			end
		end
	end
	table.sort(out)
	return out
end

local function capFor(joint: string): number?
	local j = string.lower(joint)
	for _, key in { "knee", "elb", "sho", "hip", "pitch" } do
		if string.find(j, key, 1, true) then
			return AngleSpikes.CAPS[key]
		end
	end
	return nil
end
AngleSpikes.capFor = capFor

-- ω per frame (index i = the step into frame i; nil for the first frame or a missing value) on the unwrapped series.
function AngleSpikes.omegas(rows: { Row }, joint: string, unwrap: boolean?): ({ number? }, { number? })
	local n = #rows
	local raw: { number? } = table.create(n)
	for i, r in rows do
		local v = r[joint]
		raw[i] = if type(v) == "number" and v == v then v else nil
	end
	local theta = if unwrap == false then raw else AngleSpikes.unwrap(raw, n)
	local w: { number? } = table.create(n)
	for i = 1, n do
		local a, b = theta[i - 1], theta[i]
		if i > 1 and a ~= nil and b ~= nil then
			local dt = rows[i].t - rows[i - 1].t
			w[i] = if dt > 0 then (b - a) / dt else nil
		else
			w[i] = nil
		end
	end
	return w, theta
end

local function visFor(row: Row, joint: string): number?
	local jl = string.lower(joint)
	for k, v in row do
		if type(k) ~= "string" or string.sub(k, 1, 3) ~= "vis" then
			continue
		end
		local stem = string.lower(string.sub(k, 4))
		if stem == "" then
			continue
		end
		local bare = jl
		local side: string? = nil
		if string.sub(jl, 1, 4) == "left" then
			side, bare = "L", string.sub(jl, 5)
		elseif string.sub(jl, 1, 5) == "right" then
			side, bare = "R", string.sub(jl, 6)
		elseif string.sub(jl, -1) == "l" then
			side = "L"
		elseif string.sub(jl, -1) == "r" then
			side = "R"
		end
		if string.sub(bare, 1, #stem) ~= stem then
			continue
		end
		if type(v) == "number" then
			return v
		elseif type(v) == "table" then
			local x = if side == "L" then v[1] elseif side == "R" then v[2] else math.min(v[1] or 1, v[2] or 1)
			if type(x) == "number" then
				return x
			end
		end
	end
	return nil
end
AngleSpikes.visFor = visFor

-- Labels of frame i swapped: the summed change from frame i − 1 (the pair's joints, both sides), unswapped and swapped.
function AngleSpikes.swapChange(prev: Row, cur: Row, pair: Pair): (number?, number?)
	local du, ds = 0, 0
	for k = 1, #pair.L do
		local pl, pr, cl, cr = prev[pair.L[k]], prev[pair.R[k]], cur[pair.L[k]], cur[pair.R[k]]
		if type(pl) ~= "number" or type(pr) ~= "number" or type(cl) ~= "number" or type(cr) ~= "number" then
			return nil, nil
		end
		du += math.abs(cl - pl) + math.abs(cr - pr)
		ds += math.abs(cr - pl) + math.abs(cl - pr)
	end
	return du, ds
end

function AngleSpikes.isSwap(du: number?, ds: number?): boolean
	return du ~= nil and ds ~= nil and du > AngleSpikes.SWAP_MIN and ds < AngleSpikes.SWAP_RATIO * du
end

-- A copy of the rows with every joint column unwrapped (the swap and key rules compare angles across frames, so a
-- shoulder passing overhead, stored as 179 -> -179, must read 179 -> 181).
function AngleSpikes.unwrapRows(rows: { Row }): { Row }
	local out: { Row } = table.create(#rows)
	for i, r in rows do
		out[i] = table.clone(r)
	end
	for _, joint in AngleSpikes.jointsOf(rows) do
		local raw: { number? } = table.create(#rows)
		for i, r in rows do
			local v = r[joint]
			raw[i] = if type(v) == "number" and v == v then v else nil
		end
		local u = AngleSpikes.unwrap(raw, #rows)
		for i = 1, #rows do
			if u[i] ~= nil then
				out[i][joint] = u[i]
			end
		end
	end
	return out
end

-- The index of the frame nearest `at`, and the window of frames within ±frames of it (by index: dropped frames don't
-- shrink it).
function AngleSpikes.nearestWindow(rows: { Row }, at: number, frames: number): (number, number, number)
	local best, bestD = 1, math.huge
	for i, r in rows do
		local d = math.abs(r.t - at)
		if d < bestD then
			best, bestD = i, d
		end
	end
	return best, math.max(1, best - frames), math.min(#rows, best + frames)
end

-- All flags of one segment, ordered by frame then joint.
function AngleSpikes.scanSegment(segment: string, rows: { Row }, opts: Opts?): { Flag }
	local o: Opts = opts or {}
	local floor = o.floor or AngleSpikes.FLOOR
	local K = o.K or AngleSpikes.K
	local W = AngleSpikes.WINDOW
	local flags: { Flag } = {}
	local function add(i: number, joint: string, omega: number, reason: string)
		table.insert(
			flags,
			{ segment = segment, t = rows[i].t, joint = joint, omega = omega, reason = reason }
		)
	end
	local n = #rows
	for _, joint in AngleSpikes.jointsOf(rows) do
		local w, theta = AngleSpikes.omegas(rows, joint, o.unwrap)
		local cap = if o.measured then capFor(joint) else nil
		for i = 2, n do
			local wi = w[i]
			if wi == nil then
				continue
			end
			local near: { number } = {}
			for j = math.max(2, i - W), math.min(n, i + W) do
				local wj = w[j]
				if j ~= i and wj ~= nil then
					table.insert(near, math.abs(wj))
				end
			end
			if math.abs(wi) > math.max(floor, K * median(near)) then
				add(i, joint, wi, "spike")
			end
			local wn = w[i + 1]
			local a, b, c = theta[i - 1], theta[i], theta[i + 1]
			if
				wn ~= nil
				and a ~= nil
				and b ~= nil
				and c ~= nil
				and math.abs(wi) > floor
				and math.abs(wn) > floor
				and wi * wn < 0
				and math.abs(c - a) < AngleSpikes.OUT_BACK * math.abs(b - a)
			then
				add(i, joint, wi, "out_and_back")
			end
			if cap ~= nil and math.abs(wi) > cap then
				add(i, joint, wi, "physiological_cap")
			end
		end
		for i = 1, n do
			local v = visFor(rows[i], joint)
			if v ~= nil and v < AngleSpikes.VIS_MIN then
				add(i, joint, w[i] or 0, "low_visibility")
			end
		end
	end
	local swapRows = if o.unwrap == false then rows else AngleSpikes.unwrapRows(rows)
	for _, pair in o.pairs or {} do
		for i = 2, n do
			local du, ds = AngleSpikes.swapChange(swapRows[i - 1], swapRows[i], pair)
			if AngleSpikes.isSwap(du, ds) then
				local dt = rows[i].t - rows[i - 1].t
				add(i, pair.name, if dt > 0 then (du :: number) / dt else 0, "lr_swap")
			end
		end
	end
	table.sort(flags, function(x, y)
		if x.t ~= y.t then
			return x.t < y.t
		end
		if x.joint ~= y.joint then
			return x.joint < y.joint
		end
		return x.reason < y.reason
	end)
	return flags
end

-- Every segment, sorted by name.
function AngleSpikes.scan(input: Input, opts: Opts?): { Flag }
	local names: { string } = {}
	for name in input.segments do
		table.insert(names, name)
	end
	table.sort(names)
	local out: { Flag } = {}
	for _, name in names do
		for _, f in AngleSpikes.scanSegment(name, input.segments[name], opts) do
			table.insert(out, f)
		end
	end
	return out
end

function AngleSpikes.inWindow(f: Flag, windows: { Window }): Window?
	for _, w in windows do
		if w.segment == f.segment and f.t >= w.t0 - 1e-6 and f.t <= w.t1 + 1e-6 then
			return w
		end
	end
	return nil
end

-- Counts by reason (and the number inside the windows).
function AngleSpikes.summary(flags: { Flag }, windows: { Window }?): ({ [string]: number }, number)
	local by: { [string]: number } = {}
	local inside = 0
	for _, f in flags do
		by[f.reason] = (by[f.reason] or 0) + 1
		if windows and AngleSpikes.inWindow(f, windows) then
			inside += 1
		end
	end
	return by, inside
end

-- Swap-corrected copy of a segment (unwrapped first): walking forward, frame i's L / R labels of a pair are exchanged when the swapped
-- labels are much closer to the (already corrected) previous frame, by the lr_swap rule. Returns the rows and the
-- times relabelled per pair.
function AngleSpikes.correctSwaps(rows: { Row }, pairs: { Pair }): ({ Row }, { [string]: { number } })
	local out = AngleSpikes.unwrapRows(rows)
	local fixed: { [string]: { number } } = {}
	for _, pair in pairs do
		fixed[pair.name] = {}
		for i = 2, #out do
			local du, ds = AngleSpikes.swapChange(out[i - 1], out[i], pair)
			if AngleSpikes.isSwap(du, ds) then
				for k = 1, #pair.L do
					local l, r = pair.L[k], pair.R[k]
					out[i][l], out[i][r] = out[i][r], out[i][l]
				end
				table.insert(fixed[pair.name], out[i].t)
			end
		end
	end
	return out, fixed
end

-- §10.7c key poses re-derived from a measured segment: per key, the median of every labelled column (unwrapped) over
-- the frame nearest t0 + key and `span` frames each side (§10.7c: ±2), then the roles as §10.7c's method: step leg = the side with the more flexed (larger) hip,
-- kick = the other; reach arm = the side with the higher shoulder, support = the other. trunk = pitch + offset.
export type KeyPose = {
	trunk: number,
	stepHip: number,
	stepKnee: number,
	kickHip: number,
	kickKnee: number,
	reachShoulder: number,
	reachElbow: number,
	supportShoulder: number,
	supportElbow: number,
	frames: number,
}
AngleSpikes.KEY_COLUMNS = {
	"trunk",
	"stepHip",
	"stepKnee",
	"kickHip",
	"kickKnee",
	"reachShoulder",
	"reachElbow",
	"supportShoulder",
	"supportElbow",
}

function AngleSpikes.keyPose(rows: { Row }, at: number, span: number, trunkOffset: number): KeyPose
	local cols: { [string]: { number } } = {}
	local frames = 0
	local unwrapped = AngleSpikes.unwrapRows(rows)
	local _, i0, i1 = AngleSpikes.nearestWindow(unwrapped, at, span)
	for i = i0, i1 do
		local r = unwrapped[i]
		do
			frames += 1
			for _, c in { "pitch", "hipL", "kneeL", "hipR", "kneeR", "shoL", "elbL", "shoR", "elbR" } do
				local v = r[c]
				if type(v) == "number" then
					cols[c] = cols[c] or {}
					table.insert(cols[c], v)
				end
			end
		end
	end
	local m: { [string]: number } = {}
	for c, xs in cols do
		m[c] = median(xs)
	end
	local legL = (m.hipL or 0) >= (m.hipR or 0)
	local armL = (m.shoL or 0) >= (m.shoR or 0)
	return {
		trunk = (m.pitch or 0) + trunkOffset,
		stepHip = if legL then m.hipL else m.hipR,
		stepKnee = if legL then m.kneeL else m.kneeR,
		kickHip = if legL then m.hipR else m.hipL,
		kickKnee = if legL then m.kneeR else m.kneeL,
		reachShoulder = if armL then m.shoL else m.shoR,
		reachElbow = if armL then m.elbL else m.elbR,
		supportShoulder = if armL then m.shoR else m.shoL,
		supportElbow = if armL then m.elbR else m.elbL,
		frames = frames,
	} :: any
end

return AngleSpikes
