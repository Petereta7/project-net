--!strict
-- T-087 step 3 (A-063 / Q-026): keyframe snapshots of the replay rigs' animation state.
--
-- A replay rig's pose depends on its whole animation history (blends, breath / flight phases, the R-020 planted-foot
-- points), so a seek that re-simulates only a short pre-roll lands on a slightly different pose than continuous play,
-- and the re-simulation costs ~2 s of frames. Instead, every `every` frames of a *canonical* run (one that began at the
-- fresh state before frame 1 and stepped every frame since) the driver stores a plain-data copy of every rig's state.
-- A seek restores the nearest checkpoint <= k and steps forward at most `every - 1` frames, so it equals continuous
-- play exactly, for any seek order. A budgeted warm-up fills the checkpoints in the background (the display state is
-- captured before and re-applied after, inside one render step, so the user never sees the warm-up frames).
--
-- Pure: the rigs are reached only through the Hooks the caller gives (BodyAnimator), so Lune tests drive it with stubs.

local AnimCheckpoint = {}

-- Deep copy of plain data. Non-tables (numbers, CFrames, Instances, functions) are returned as they are; frozen tables
-- and tables already in `memo` are shared (memo maps original -> copy, so aliasing inside one capture survives:
-- a one-shot's `from` that is the state's `output` stays the same table after a restore). Metatables are kept.
function AnimCheckpoint.copy(value: any, memo: { [any]: any }): any
	if type(value) ~= "table" then
		return value
	end
	if table.isfrozen(value) then
		return value
	end
	local seen = memo[value]
	if seen ~= nil then
		return seen
	end
	local out = {}
	memo[value] = out
	for key, v in value do
		out[AnimCheckpoint.copy(key, memo)] = AnimCheckpoint.copy(v, memo)
	end
	local mt = getmetatable(value)
	if mt ~= nil then
		setmetatable(out, mt)
	end
	return out
end

-- A memo that shares the given tables by reference (caches that are never mutated in place, e.g. pose tables).
function AnimCheckpoint.sharedMemo(shared: { any }): { [any]: any }
	local memo = {}
	for _, t in shared do
		memo[t] = t
	end
	return memo
end

local function cloneMemo(base: { [any]: any }?): { [any]: any }
	local memo = {}
	if base then
		for k, v in base do
			memo[k] = v
		end
	end
	return memo
end

-- Copies `fields` of `state` into a new table (one memo across the fields, seeded from `shared`).
function AnimCheckpoint.capture(
	state: { [string]: any },
	fields: { string },
	shared: { [any]: any }?
): { [string]: any }
	local memo = cloneMemo(shared)
	local out = {}
	for _, name in fields do
		out[name] = AnimCheckpoint.copy(state[name], memo)
	end
	return out
end

-- Writes a copy of `snap`'s fields back into `state` (copied again, so the snapshot stays pristine for the next
-- restore). Every listed field is assigned, nil included.
function AnimCheckpoint.apply(
	state: { [string]: any },
	snap: { [string]: any },
	fields: { string },
	shared: { [any]: any }?
)
	local memo = cloneMemo(shared)
	for _, name in fields do
		state[name] = AnimCheckpoint.copy(snap[name], memo)
	end
end

-- Driver ---------------------------------------------------------------------------------------------------------

export type Hooks<S> = {
	frames: number, -- frames in the track (1..frames)
	step: (k: number) -> (), -- advance every rig onto frame k (from the state after frame k - 1)
	reset: () -> (), -- the fresh state before frame 1
	capture: () -> S, -- a self-contained copy of every rig's animation state (and joint transforms)
	apply: (snap: S) -> (), -- restore a capture (must not modify it)
	prerollStart: (k: number) -> number, -- the old seek's first re-simulated frame (AnimSource.prerollStart)
}

export type Driver<S> = {
	hooks: Hooks<S>,
	every: number,
	points: { [number]: S }, -- frame (a multiple of `every`) -> canonical capture after stepping it
	count: number,
	shown: number?, -- the frame the rigs show (nil = none yet)
	canonical: boolean, -- the shown state equals continuous play from frame 1
	cursor: { k: number, snap: S? }?, -- the warm-up's canonical position (snap nil = the reset state at k 0)
	warmDone: boolean,
	steps: number, -- frames stepped so far (all paths; cost metric for tests and the Studio row)
}

function AnimCheckpoint.driver<S>(hooks: Hooks<S>, every: number): Driver<S>
	assert(every >= 1, "AnimCheckpoint.driver: every >= 1")
	return {
		hooks = hooks,
		every = math.floor(every),
		points = {},
		count = 0,
		shown = nil,
		canonical = false,
		cursor = nil,
		warmDone = hooks.frames <= 0,
		steps = 0,
	}
end

-- The track grew to `frames` (T-087 buffered start: frames arrive while it plays). Frames 1..old are unchanged and
-- each step depends only on the frames up to it, so every stored checkpoint stays exact; the warm-up resumes for the
-- new grid frames.
function AnimCheckpoint.extend<S>(d: Driver<S>, frames: number)
	assert(frames >= d.hooks.frames, "AnimCheckpoint.extend: a track only grows")
	if frames > d.hooks.frames then
		d.hooks.frames = frames
		d.warmDone = false
	end
end

-- The nearest stored checkpoint frame <= k (0 = the reset state, always available).
function AnimCheckpoint.nearest<S>(d: Driver<S>, k: number): number
	local c = math.floor(k / d.every) * d.every
	while c > 0 do
		if d.points[c] ~= nil then
			return c
		end
		c -= d.every
	end
	return 0
end

-- Steps frames a+1..b on a canonical run, storing every grid frame not stored yet.
local function stepCanonical<S>(d: Driver<S>, a: number, b: number)
	for j = a + 1, b do
		d.hooks.step(j)
		d.steps += 1
		if j % d.every == 0 and d.points[j] == nil then
			d.points[j] = d.hooks.capture()
			d.count += 1
		end
	end
end

local function restoreTo<S>(d: Driver<S>, c: number)
	if c == 0 then
		d.hooks.reset()
	else
		d.hooks.apply(d.points[c] :: S)
	end
end

export type Plan = "none" | "forward" | "restore" | "preroll"

-- Which path `show(k)` takes (pure decision, table-tested):
--  * "forward": the shown state is canonical and stepping on from it is no dearer than restoring the nearest point
--    or the pre-roll seek;
--  * "restore": restore the nearest checkpoint c and step c+1..k, when that costs no more than the old pre-roll seek;
--  * "preroll": the old path (reset, re-simulate from prerollStart(k)); not exact, used only before the warm-up has
--    reached k. A non-canonical forward step within the pre-roll window also stays on the old path ("forward").
function AnimCheckpoint.plan<S>(d: Driver<S>, k: number): (Plan, number)
	local shown = d.shown
	if shown == k then
		return "none", k
	end
	local c = AnimCheckpoint.nearest(d, k)
	local start = d.hooks.prerollStart(k)
	-- forward from a canonical shown frame only when it is no dearer than restoring, nor than the pre-roll seek (a
	-- long skip from frame 1 must not step hundreds of frames in one render frame; the warm-up fixes it up later)
	if shown and k > shown and d.canonical and shown >= c and shown >= start - 1 then
		return "forward", shown
	end
	if c >= start - 1 then
		return "restore", c
	end
	if shown and k > shown and shown >= start - 1 then
		return "forward", shown -- non-canonical, within the pre-roll window (as before T-087 step 3)
	end
	return "preroll", start
end

-- Shows frame k (1..frames).
function AnimCheckpoint.show<S>(d: Driver<S>, k: number)
	local plan, from = AnimCheckpoint.plan(d, k)
	if plan == "none" then
		return
	elseif plan == "forward" then
		if d.canonical then
			stepCanonical(d, from, k)
		else
			for j = from + 1, k do
				d.hooks.step(j)
				d.steps += 1
			end
		end
	elseif plan == "restore" then
		restoreTo(d, from)
		stepCanonical(d, from, k)
		d.canonical = true
	else
		d.hooks.reset()
		for j = from, k do
			d.hooks.step(j)
			d.steps += 1
		end
		d.canonical = false
	end
	d.shown = k
end

-- The last grid frame of the track (no checkpoint is needed past it).
local function lastGrid<S>(d: Driver<S>): number
	return math.floor(d.hooks.frames / d.every) * d.every
end

-- Fills checkpoints in the background while `budget()` returns true (checked between frames; at least one frame is
-- stepped per call). The display state is captured first and re-applied at the end, so the rigs show what they
-- showed. Once the warm-up covers a non-canonical shown frame, the frame is re-shown from its checkpoint (exact).
-- Returns true when every checkpoint exists.
function AnimCheckpoint.warm<S>(d: Driver<S>, budget: () -> boolean): boolean
	if d.warmDone then
		return true
	end
	local h = d.hooks
	local last = lastGrid(d)
	local display = h.capture()
	local cur: { k: number, snap: S? } = d.cursor or { k = 0, snap = nil }
	-- skip over checkpoints a seek or forward play already stored
	local function skip()
		while cur.k + d.every <= last and d.points[cur.k + d.every] ~= nil do
			cur.k += d.every
			cur.snap = nil
		end
	end
	skip()
	if cur.k >= last then
		d.warmDone = true
	else
		if cur.snap then
			h.apply(cur.snap :: S)
		else
			restoreTo(d, cur.k)
		end
		local first = true
		while cur.k < last and (first or budget()) do
			first = false
			stepCanonical(d, cur.k, cur.k + 1)
			cur.k += 1
			if cur.k % d.every == 0 then
				local before = cur.k
				skip()
				if cur.k ~= before then
					restoreTo(d, cur.k)
				end
			end
		end
		if cur.k >= last then
			d.warmDone = true
			cur.snap = nil
		else
			cur.snap = if cur.k % d.every == 0 and d.points[cur.k] ~= nil then nil else h.capture()
		end
	end
	d.cursor = cur
	h.apply(display)
	local shown = d.shown
	if shown and not d.canonical and AnimCheckpoint.nearest(d, shown) >= h.prerollStart(shown) - 1 then
		d.shown = nil
		AnimCheckpoint.show(d, shown)
	end
	return d.warmDone
end

return AnimCheckpoint
