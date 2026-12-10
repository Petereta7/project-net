--!strict
-- SpikeFxModel (T-194 part 2): the pure bookkeeping behind the pooled spike VFX view (client/Controllers/SpikeFx).
-- No Instances, no clock reads: the view passes `now` (GameClock.localNow) and applies what comes back.
--
--   * Impacts: a fixed pool of rigs (Config.Anim.Fx.Spike.Pool). contact() takes a free rig (or the oldest one, which
--     the view clears first), step() hands out this frame's :Emit calls (FxMath.due: each once, at any fps) and frees
--     the rig once the plan's last particle is dead.
--   * Wind-ups: one per charging hitter (keyed by its character), from a pool of WindupPool. windup() says when to
--     start the rate emitter + the first core, when to rewrite the own size (ChargeWriteRate), when to re-emit the core
--     (its Lifetime is over and the hold goes on) and when to clear (the hold ended, the contact, the character left).
--   * The trail: on while a spike path is drawn, inside Trail.Window, at speed (FxMath.trailOn). A new non-spike path
--     clears it; the server's echo of the same spike (a new Spike path inside the window) keeps the spike's clock.
--   * clearAll(): practice reset, death, rally end, replay: every rig, every wind-up and the trail (L6).
--
-- Cosmetic, client only: nothing here feeds the sim, so the default hash doesn't move.

local Config = require("./Config")
local FeedbackMath = require("./FeedbackMath")
local FlashLimit = require("./FlashLimit")
local FxKitOpts = require("./FxKitOpts")
local FxMath = require("./FxMath")
local Tune = require("./Tune")

local SpikeFxModel = {}

export type Impact = {
	plan: { FxMath.Emit },
	start: number,
	last: number?, -- the previous step's time since the contact (nil before the first step)
	ends: number, -- seconds after the contact when the last particle dies
}

export type Windup = {
	slot: number,
	since: number,
	coreAt: number, -- when the core was last emitted
	lastWrite: number?, -- the own size's last rewrite
}

export type Model = {
	impacts: { [number]: Impact }, -- rig -> what it plays (absent = free)
	pool: number,
	windups: { [any]: Windup },
	freeWindups: { number },
	trailAt: number?, -- when the drawn spike path began (nil = no spike path drawn)
	windupPool: number,
}

export type Fired = { slot: number, emit: FxMath.Emit }

-- "start": take a rig, start the rate emitter, emit the core; "write": rewrite the own size; "core": re-emit the core;
-- "clear": stop + clear the rig and give it back; "none": nothing this frame.
export type WindupAction = "start" | "write" | "core" | "clear" | "none"

function SpikeFxModel.new(pool: number?, windupPool: number?): Model
	local n = pool or Config.Anim.Fx.Spike.Pool
	local w = windupPool or Config.Anim.Fx.Spike.WindupPool
	local free: { number } = {}
	for i = w, 1, -1 do
		table.insert(free, i) -- popped from the end: rig 1 first
	end
	return { impacts = {}, pool = n, windups = {}, freeWindups = free, trailAt = nil, windupPool = w }
end

-- A spike contact at `now` with this viewer's plan: the rig it plays on, and whether that rig was still playing an
-- older spike (the view clears it before the new emits).
function SpikeFxModel.contact(m: Model, now: number, plan: { FxMath.Emit }): (number, boolean)
	local slot, oldest = nil :: number?, math.huge
	for i = 1, m.pool do
		local imp = m.impacts[i]
		if not imp then
			slot = i
			break
		elseif imp.start < oldest then
			slot, oldest = i, imp.start
		end
	end
	local i = slot :: number
	local stolen = m.impacts[i] ~= nil
	m.impacts[i] = { plan = plan, start = now, last = nil, ends = FxMath.endTime(plan) }
	return i, stolen
end

-- This frame's emits on every rig (in rig order, each rig's in plan order); rigs whose particles are all dead are
-- freed. A rig freed here needs nothing from the view (its particles have died on their own).
function SpikeFxModel.step(m: Model, now: number): { Fired }
	local out: { Fired } = {}
	for i = 1, m.pool do
		local imp = m.impacts[i]
		if imp then
			local t = now - imp.start
			for _, e in FxMath.due(imp.plan, imp.last, t) do
				table.insert(out, { slot = i, emit = e })
			end
			imp.last = t
			if t >= imp.ends then
				m.impacts[i] = nil
			end
		end
	end
	return out
end

-- Rigs still playing (the view's render skips its work at 0).
function SpikeFxModel.active(m: Model): number
	local n = 0
	for _ in m.impacts do
		n += 1
	end
	for _ in m.windups do
		n += 1
	end
	return n
end

local function coreLife(): number
	local core = FxMath.layer("Spike", "ChargeCore")
	return if core then core.Lifetime else math.huge
end

-- One hitter's wind-up this frame. `charging` = its hold is SpikeCharge (and the viewer sees wind-ups at all);
-- `own` = the local player's (only the own size follows the charge: R5). Returns the action and the rig.
function SpikeFxModel.windup(
	m: Model,
	key: any,
	charging: boolean,
	own: boolean,
	now: number
): (WindupAction, number?)
	local w = m.windups[key]
	if not charging then
		if w then
			m.windups[key] = nil
			table.insert(m.freeWindups, w.slot)
			return "clear", w.slot
		end
		return "none", nil
	end
	if not w then
		local slot = table.remove(m.freeWindups)
		if not slot then
			return "none", nil -- every rig busy: this hitter shows no wind-up (never steals a live one)
		end
		m.windups[key] = { slot = slot, since = now, coreAt = now, lastWrite = if own then now else nil }
		return "start", slot
	end
	if now - w.coreAt >= coreLife() - 1e-9 then
		w.coreAt = now
		if own then
			w.lastWrite = now
		end
		return "core", w.slot
	end
	if own and FxMath.chargeWriteDue(w.lastWrite, now) then
		w.lastWrite = now
		return "write", w.slot
	end
	return "none", w.slot
end

-- Wind-ups whose key is not in `present` (the character left / died / respawned): cleared. Returns their rigs.
function SpikeFxModel.sweep(m: Model, present: { [any]: boolean }): { number }
	local out: { number } = {}
	for key, w in m.windups do
		if not present[key] then
			m.windups[key] = nil
			table.insert(m.freeWindups, w.slot)
			table.insert(out, w.slot)
		end
	end
	table.sort(out)
	return out
end

-- The drawn ball changed path. `spike` = the new path is a spike. Returns true when the trail must be cleared now
-- (a spike's trail was showing and this path is not the same spike).
function SpikeFxModel.path(m: Model, spike: boolean, now: number): boolean
	local at = m.trailAt
	local inWindow = at ~= nil and now - at < Tune.get("Anim.Fx.Trail.Window")
	if spike then
		if inWindow then
			return false -- the server's echo of the spike we already draw: one trail, one clock
		end
		m.trailAt = now
		return at ~= nil
	end
	m.trailAt = nil
	return at ~= nil
end

-- Is the trail on this frame (the drawn ball's speed in studs/s)?
function SpikeFxModel.trailOn(m: Model, now: number, speed: number): boolean
	local at = m.trailAt
	return FxMath.trailOn(if at then now - at else nil, speed)
end

export type Cleared = { impacts: { number }, windups: { number }, trail: boolean }

-- Practice reset, death, rally end, replay: every rig, wind-up and the trail go. Returns what was live, for the view.
function SpikeFxModel.clearAll(m: Model): Cleared
	local out: Cleared = { impacts = {}, windups = {}, trail = m.trailAt ~= nil }
	for i = 1, m.pool do
		if m.impacts[i] then
			table.insert(out.impacts, i)
			m.impacts[i] = nil
		end
	end
	for key, w in m.windups do
		table.insert(out.windups, w.slot)
		table.insert(m.freeWindups, w.slot)
		m.windups[key] = nil
	end
	table.sort(out.windups)
	m.trailAt = nil
	return out
end

-- UserGameSettings.SavedQualityLevel's value (0 = Automatic, 1..10) -> FxMath's quality.
function SpikeFxModel.quality(saved: number?): number
	if saved == nil or saved ~= saved or saved < 1 then
		return Config.Anim.Fx.AutoQuality
	end
	return math.clamp(math.floor(saved), 1, 10)
end

export type Props = {
	size: { FxMath.Key },
	transparency: { FxMath.Key },
	zOffset: number,
	lifetime: number, -- the longest particle's (T-250: LifetimeRange's max)
	lifetimeMin: number, -- T-250: the shortest particle's (= lifetime without a LifetimeRange)
	-- A-281: ParticleEmitter.Acceleration { x, y, z } (world studs/s^2); always three numbers, zero for a layer without
	-- one, so the pooled emitter is reset when the next emit draws another layer
	acceleration: { number },
}

-- One layer's per-viewer emitter values: Size keys x FxMath.sizeScale, the aligned variant's transparency and
-- ZOffset, the (Spike.Life-scaled) lifetime. Set on the pooled emitter right before its :Emit. `mul` (T-196): the
-- impact's chargeScale / the Stillpoint release's releaseScale.
function SpikeFxModel.props(
	layer: FxMath.Layer,
	v: {
		own: boolean,
		charge: number?,
		dist: number?,
		aligned: boolean,
		mul: number?,
	}
): Props
	local s = FxMath.sizeScale(layer, v)
	local size: { FxMath.Key } = {}
	for _, k in layer.Size do
		table.insert(size, { k[1], k[2] * s })
	end
	local lo, hi = FxMath.lifetimeRange(layer)
	return {
		size = size,
		transparency = FxMath.transparency(layer, v.aligned),
		zOffset = FxMath.zOffset(layer, v.aligned),
		lifetime = hi,
		lifetimeMin = lo,
		acceleration = SpikeFxModel.acceleration(layer),
	}
end

-- A-281: a layer's world acceleration { x, y, z } (N13.luau's flecks fall at 16 studs/s^2); none = { 0, 0, 0 }.
function SpikeFxModel.acceleration(layer: FxMath.Layer): { number }
	local a = layer.Acceleration
	if type(a) ~= "table" then
		return { 0, 0, 0 }
	end
	return { a[1] or 0, a[2] or 0, a[3] or 0 }
end

-- T-250: how one emit draws on the pooled emitter (every emit sets all three: the rigs are pooled). A shape's squash
-- (the flat / band burst) draws upright (FacingCameraWorldUp, Rotation 0); else the layer's own Squash keys (pass 3's
-- needle sparks; none = 0) in its own orientation, and Rotation from FxMath.burstRotation (the burst aimed along
-- v_out's screen angle for this viewer; `angle` nil = not aimed).
-- T-256 part C item 3: a shape drawing a pass-5 sheet (shape.sheet) drops its squash (the painted band is the band) and
-- takes the sheet's Rotation where its Layout fixes one (the block band along the net).
-- T-270: `across` = how much of v_out lies across this viewer's screen (FxMath.screenAcross): a Radial layer seen
-- head-on goes random 0..360 (FxMath.burstRotation).
export type EmitLook = { squash: { FxMath.Key }, upright: boolean, rotation: { number } }
function SpikeFxModel.emitLook(layer: FxMath.Layer, shape: Shape?, angle: number?, across: number?): EmitLook
	local sheet = if shape and shape.sheet then FxMath.sheetLayout(shape.sheet) else nil
	if sheet and sheet.Rotation then
		return {
			squash = layer.Squash or { { 0, 0 }, { 1, 0 } },
			upright = false,
			rotation = { sheet.Rotation[1], sheet.Rotation[2] },
		}
	end
	if shape and shape.squash and shape.squash ~= 0 and not sheet then
		return { squash = { { 0, shape.squash }, { 1, shape.squash } }, upright = true, rotation = { 0, 0 } }
	end
	return {
		squash = layer.Squash or { { 0, 0 }, { 1, 0 } },
		upright = false,
		rotation = FxMath.burstRotation(layer, angle, across),
	}
end

-- T-188 part A / T-251: one touch's view (ContactFeedback.Impact) on the pooled spike rigs, in the touch's own palette
-- (FeedbackMath.impactColors), sized / timed / faded by its tier (FeedbackMath.impactTier). T-251
-- (docs/art/vfx/pass3/PER_ACTION.md): a touch draws ONLY the layers its row names (Config.Feedback.Impact.Rows; a remote
-- viewer the row's Remote sub-row), so only the spike, the jump serve, the stuff and the floater's pop burst:
--   * the input frame (`layers.burst`): ImpactBurst on Burst rows, ShockRing on Ring rows, FloorRing on Floor rows;
--   * the graded layer (the echo in time: `layers.sparkle`; a remote touch's speed tier: stage "remote"): Sparks x
--     tier.sparks (0 = none), and the white ImpactCore on White rows (own only; the Flash gate is the view's).
-- T-256 part C item 1: sizes are absolute studs. `mul` = tier.size / the main layer's peak (SpikeFxModel.mainLayer: the
-- burst, else the ring) x `scale` (the rally's size, T-199) x chargeScale(charge) / chargeScale(1) on Spike rows (T-196;
-- tier.size is the peak at charge 1, distance 0, BurstScale 1); `life` = tier.life / the main layer's lifetime;
-- `alpha` the tier's. nil = nothing to draw (culled, ImpactEffects off, an echo whose sparkle came too late, a row that
-- draws no layer: a set, a feint). `_marker` (the public perfect marker) draws nothing since T-251 (a receive or a set
-- never sparks; T-251 slice 2's set ribbon reads it).
-- T-251 slice 2 / T-256 item 2: the touch-only layers (FxMath.plan("Touch")) where the row names a count: Glint x
-- tier.glints and Linger x tier.linger on the graded layer (Linger: spike / jump serve / stuff; never remote), Puff x
-- tier.puffs and Dust x tier.dust on the input frame; each in its own absolute studs / lifetime (shapes: mul = tier.scale
-- x `scale`, ownLife).
-- Slice 2: `shapes` = the per-touch shapes by layer name (Config.Feedback.Impact.Shapes): the band burst + net-plane
-- sparks, the net-plane ring. A layer without an entry plays the recipe's own shape.
export type Shape = {
	net: boolean?, -- emit along the net's normal (world X) instead of v_out: the ring / sparks lie in the net plane
	spread: { number }?, -- Sparks: { min, max } degrees off the direction instead of the layer's SpreadDeg
	squash: number?, -- ParticleEmitter.Squash (< 0 = wider than tall), drawn upright (FacingCameraWorldUp, Rotation 0)
	life: number?, -- this layer's lifetime, s, instead of its own x the touch's `life`
	-- T-251 slice 2: the touch-only layers keep their own absolute size and lifetime: `mul` = this layer's size
	-- multiplier instead of the touch's (the Remote Scale x the rally scale), `ownLife` = its own lifetime unscaled
	mul: number?,
	ownLife: boolean?,
	-- T-256 part C item 3: the pass-5 sheet (a Textures key) this layer draws on this touch (FxMath.touchSheet; nil =
	-- the layer's own sheet)
	sheet: string?,
}

-- T-256 part C item 3: what a pooled emitter draws for one emit (every emit sets all three: the rigs are pooled and
-- the next touch may draw another sheet): `key` = the Textures key (nil = nothing uploaded: the caller writes ""),
-- `flipbook` / `mode` = ParticleFlipbookLayout / ParticleFlipbookMode names.
-- T-258 part C item 1: `random` = a Random sheet draws one static cell per particle (FlipbookStartRandom on,
-- FlipbookFramerate 0); every other emit writes it off (the rigs are pooled).
export type SheetDraw = { key: string?, flipbook: string, mode: string, random: boolean }
function SpikeFxModel.sheetDraw(layer: FxMath.Layer, shape: Shape?): SheetDraw
	local key = if shape then shape.sheet else nil
	local lay = if key then FxMath.sheetLayout(key) else nil
	if key and lay then
		return { key = key, flipbook = lay.Flipbook, mode = lay.Mode, random = lay.Mode == "Random" }
	end
	return { key = FxMath.textureKey(layer), flipbook = layer.Flipbook, mode = "OneShot", random = false }
end

export type TouchView = {
	plan: { FxMath.Emit },
	mul: number,
	life: number,
	alpha: number,
	palette: string,
	white: boolean,
	shapes: { [string]: Shape },
}

-- T-188 part A slice 2 / T-251: the shapes a tier's row flags (Band: the burst squashed into a band, the sparks radial in
-- the net plane; NetRing: the thin ring in the net plane, BandLife s next to a burst, else the row's own life). Pure;
-- touchView puts them on the view.
function SpikeFxModel.shapes(tier: FeedbackMath.ImpactTier): { [string]: Shape }
	local cfg = (Config.Feedback.Impact :: any).Shapes
	local out: { [string]: Shape } = {}
	-- T-250 pass 3: burst rows keep the Sparks layer's forward cone around v_out (no shape)
	if tier.band then
		out.ImpactBurst = { squash = cfg.BandSquash }
		out.Sparks = { net = true, spread = { 90, 90 } }
	end
	if tier.ring and tier.netRing then
		out.ShockRing = { net = true, life = if tier.burst then cfg.BandLife else nil }
	end
	return out
end

-- T-256 part C item 1: a layer's peak size, studs at x1 (its largest Size key).
function SpikeFxModel.peak(layer: FxMath.Layer): number
	local p = 0
	for _, k in layer.Size do
		p = math.max(p, k[2])
	end
	return p
end

-- T-256 part C item 1: the layer a row's Size and Life are measured on: the burst on Burst rows (and rows with no
-- ring), else the ring. T-258 part C slice 1: as this viewer draws it on this touch (FxMath.touchLook; `own` nil =
-- the recipe's layer).
function SpikeFxModel.mainLayer(tier: FeedbackMath.ImpactTier, own: boolean?): FxMath.Layer
	local name = if tier.burst or not tier.ring then "ImpactBurst" else "ShockRing"
	local layer = FxMath.layer("Spike", name) :: FxMath.Layer
	if own == nil then
		return layer
	end
	return FxMath.touchLook(tier.kind, layer, own)
end

-- T-251 slice 2: each touch-only layer's count on the ImpactTier
-- T-258: Ink; A-279: InkFleck
local TOUCH_COUNT =
	{ Glint = "glints", Puff = "puffs", Dust = "dust", Linger = "linger", Ink = "ink", InkFleck = "inkFleck" }
-- ... and its row field (SpikeFxModel.sparkFan)
local ROW_FIELD = {
	Sparks = "Sparks",
	Glint = "Glints",
	Puff = "Puffs",
	Dust = "Dust",
	Linger = "Linger",
	Ink = "Ink",
	InkFleck = "InkFleck",
}
-- T-258 part C item 7 / A-279: the layers the sheet budget drops first (the ink: the tongues and the flecks)
local INK = { Ink = true, InkFleck = true }

-- T-258 part C item 7 (pass5/README.md "Budget"): the most flipbook sheets one touch may draw on this graphics quality
-- (Config.Anim.Fx.SheetBudget: Max at quality <= Quality; nil = no cap above it). The stuff block runs 3 (star 12, the
-- band, the ink); a capped client drops the ink first.
function SpikeFxModel.sheetBudget(quality: number): number?
	local b = Config.Anim.Fx.SheetBudget
	if quality == quality and quality <= b.Quality then
		return b.Max
	end
	return nil
end

-- T-258 part C item 7: how many distinct flipbook sheets a touch's plan draws (a layer's touch sheet, else its own;
-- a "None" layout (the spark streaks, the core quad) is no flipbook and doesn't count).
function SpikeFxModel.sheetCount(plan: { FxMath.Emit }, shapes: { [string]: Shape }): number
	local seen: { [string]: boolean } = {}
	local n = 0
	for _, e in plan do
		local draw = SpikeFxModel.sheetDraw(e.layer, shapes[e.layer.Name])
		local key = draw.key or FxMath.textureKey(e.layer) or e.layer.Texture
		if draw.flipbook ~= "None" and not seen[key] then
			seen[key] = true
			n += 1
		end
	end
	return n
end

function SpikeFxModel.touchView(
	stage: string,
	tier: FeedbackMath.ImpactTier,
	layers: FeedbackMath.Layers,
	_marker: number?,
	scale: number?,
	charge: number?,
	v: FxMath.Viewer
): TouchView?
	if not tier.visible then
		return nil
	end
	local burst = layers.burst
	local graded = layers.sparkle or stage == "remote"
	local plan: { FxMath.Emit } = {}
	-- T-270: a Same row shows every viewer the toucher's layers (its own-only white core too: tier.white is set for
	-- them, and the core rides the graded layer, a remote touch's "remote" stage included)
	local pv: FxMath.Viewer = if tier.same and not v.own
		then { own = true, impact = v.impact, flash = v.flash, quality = v.quality }
		else v
	for _, e in FxMath.plan("Spike", pv) do
		local name = e.layer.Name
		local count = e.count
		local keep
		if name == "ImpactCore" then
			keep = tier.white and graded
		elseif name == "ImpactBurst" then
			keep = burst and tier.burst
		elseif name == "ShockRing" then
			keep = burst and tier.ring
		elseif name == "FloorRing" then
			keep = burst and tier.floor
		elseif name == "Sparks" then
			keep, count = graded and tier.sparks > 0, tier.sparks
		else
			keep = false -- T-251: a layer no row names never plays on a touch
		end
		if keep then
			table.insert(plan, { layer = e.layer, at = e.at, count = count })
		end
	end
	local s = if scale ~= nil and scale == scale then math.max(scale, 0) else 1
	local shapes = SpikeFxModel.shapes(tier)
	for _, e in FxMath.plan("Touch", v) do
		local name = e.layer.Name
		local field = TOUCH_COUNT[name]
		local count = if field then (tier :: any)[field] else 0
		local gate = if name == "Puff" or name == "Dust" then burst else graded -- T-258: Ink on the graded layer
		if gate and type(count) == "number" and count > 0 then
			table.insert(plan, { layer = e.layer, at = e.at, count = count })
			shapes[name] = { mul = tier.scale * s, ownLife = true }
		end
	end
	if #plan == 0 then
		return nil
	end
	-- T-256 part C item 3: each drawn layer's pass-5 sheet for this row (every viewer the same)
	for _, e in plan do
		local name = e.layer.Name
		local sheet = FxMath.touchSheet(tier.kind, tier.tier, name)
		if sheet then
			local sh: Shape = shapes[name] or {}
			sh.sheet = sheet
			shapes[name] = sh
		end
	end
	-- T-258 part C slice 1 (pass5/motion_v2.json): a row whose burst is a painted star carrying its own white core drops
	-- the ImpactCore quad (on every stage: the core is the echo's, the star the predict's); every drawn layer takes this touch's look for this viewer (Sheets.Look: the own-view star one ball width
	-- back along -v_out behind the ball, the sparks fanned off its line)
	local star = FxMath.touchSheet(tier.kind, tier.tier, "ImpactBurst")
	local starLayout = if star then FxMath.sheetLayout(star) else nil
	local ownCore = starLayout ~= nil and starLayout.OwnCore == true
	-- T-270: a recipe-counted layer (core / burst / rings) takes its look's Count (N13: star 13 x2); the row-counted
	-- ones (Sparks, the touch-only layers) keep the row's
	local looked: { FxMath.Emit } = {}
	for _, e in plan do
		if not (ownCore and e.layer.Name == "ImpactCore") then
			local l = FxMath.touchLook(tier.kind, e.layer, v.own)
			local count = if ROW_FIELD[e.layer.Name] then e.count else l.Count
			table.insert(looked, { layer = l, at = e.at, count = count })
		end
	end
	plan = looked
	-- T-258 part C item 7: over this quality's sheet budget -> drop the ink (the stuff's 3rd sheet)
	local budget = SpikeFxModel.sheetBudget(v.quality)
	if budget and SpikeFxModel.sheetCount(plan, shapes) > budget then
		local kept: { FxMath.Emit } = {}
		for _, e in plan do
			if not INK[e.layer.Name] then
				table.insert(kept, e)
			end
		end
		plan = kept
	end
	if #plan == 0 then
		return nil
	end
	local main = SpikeFxModel.mainLayer(tier, v.own)
	local mul = tier.size / SpikeFxModel.peak(main) * s
	if tier.kind == "Spike" then
		mul *= FxMath.chargeScale(charge) / FxMath.chargeScale(1)
	end
	return {
		plan = plan,
		mul = mul,
		life = tier.life / FxMath.lifetime(main),
		alpha = math.clamp(tier.alpha, 0, 1),
		palette = tier.palette,
		white = tier.white,
		shapes = shapes,
	}
end

-- T-258 part C slice 3 (item 5): the jump take-off swirl for one viewer (`v.own` = our own jump): one emit of
-- Config.Anim.Fx.Takeoff.Layer (the flat floor ring) at the take-off, drawn through Sheets.Look.Takeoff (own, or its
-- Remote x0.6 for every other viewer) on the sheet Fx.Takeoff.Sheet names (the v2 ring once uploaded and laid out), in its
-- own absolute studs and lifetime (mul 1, ownLife), its own neutral colours (white off; nothing in them is a palette
-- colour). Played on SpikeFx's take-off rigs (their own pool), never a touch's. nil = nothing to draw (ImpactEffects
-- off, low quality: not a LowQuality layer).
function SpikeFxModel.takeoffView(v: FxMath.Viewer): TouchView?
	local base = FxMath.layer("Spike", Config.Anim.Fx.Takeoff.Layer)
	if base == nil then
		return nil
	end
	local layer = FxMath.touchLook("Takeoff", base, v.own)
	if not FxMath.shows(layer, v) then
		return nil
	end
	-- FxMath.touchSheet's uploaded + laid-out checks on a one-row table naming Fx.Takeoff.Sheet (not an impact row)
	local sheets = Config.Anim.Fx.Sheets
	local one = {
		Touch = { Takeoff = { jump = { [layer.Name] = Config.Anim.Fx.Takeoff.Sheet } } },
		Layout = sheets.Layout,
	}
	local shapes: { [string]: Shape } = {
		[layer.Name] = {
			mul = 1,
			ownLife = true,
			sheet = FxMath.touchSheet("Takeoff", "jump", layer.Name, one),
		},
	}
	return {
		plan = { { layer = layer, at = 0, count = 1 } },
		mul = 1,
		life = 1,
		alpha = 1,
		palette = "Spike",
		white = false,
		shapes = shapes,
	}
end

-- T-188 part A slice 2: the spark emitters a rig makes for `layer` (one per fanned direction): the recipe's Count or the
-- largest count of any impact row for that layer (Sparks; T-251 slice 2: Glints / Puffs / Dust / Linger), whichever is
-- more. A Remote sub-row never counts more than its row (R3; SpikeFxModel.spec row 16).
function SpikeFxModel.sparkFan(layer: FxMath.Layer): number
	local n = layer.Count
	local field = ROW_FIELD[layer.Name]
	if not field then
		return n
	end
	for _, rows in Config.Feedback.Impact.Rows :: any do
		for _, row in rows do
			local c = row[field]
			if type(c) == "number" then
				n = math.max(n, c)
			end
		end
	end
	return n
end

-- T-188 part A slice 2: how many of a rig's `emitters` fanned directions an emit of `count` sparks uses: one per spark,
-- at least 1, at most the rig's. The recipe's 5 sparks keep their 5 directions on an 8-emitter rig.
function SpikeFxModel.fan(count: number, emitters: number): number
	local c = if count == count then math.floor(count) else 0
	return math.clamp(c, 1, math.max(emitters, 1))
end

-- T-188 part A slice 2: the spike trail's look from the spike's contact charge (FxMath.contactCharge of the drawn path's
-- launch velocity: public, after contact). charge >= Trail.Heavy.Power -> heavy: width / life x Heavy, and the
-- crackle at CrackleRate /s; else the plain trail and no crackle. nil / NaN = plain.
export type TrailLook = { heavy: boolean, width: number, life: number, crackle: number }
function SpikeFxModel.trailLook(charge: number?): TrailLook
	local heavy = charge ~= nil and charge == charge and charge >= Tune.get("Anim.Fx.Trail.Heavy.Power")
	local width, life = Tune.get("Anim.Fx.Trail.Width"), Tune.get("Anim.Fx.Trail.Life")
	if heavy then
		return {
			heavy = true,
			width = width * Tune.get("Anim.Fx.Trail.Heavy.Width"),
			life = life * Tune.get("Anim.Fx.Trail.Heavy.Life"),
			crackle = Tune.get("Anim.Fx.Trail.Heavy.CrackleRate"),
		}
	end
	return { heavy = false, width = width, life = life, crackle = 0 }
end

-- T-188 part A: `count` particles over `n` fanned emitters, the first ones one more (8 over 5 -> 2 2 2 1 1).
function SpikeFxModel.spread(count: number, n: number): { number }
	local out = {}
	local c = if count == count then math.max(math.floor(count), 0) else 0
	for i = 1, math.max(n, 0) do
		out[i] = c // n + (if i <= c % n then 1 else 0)
	end
	return out
end

-- T-188 part A: transparency keys at `alpha` x their opacity (1 - t scaled; extra fields kept). New tables.
function SpikeFxModel.fade(keys: { FxMath.Key }, alpha: number): { FxMath.Key }
	local a = if alpha == alpha then math.clamp(alpha, 0, 1) else 1
	local out = {}
	for i, k in keys do
		local copy = table.clone(k)
		copy[2] = 1 - (1 - k[2]) * a
		out[i] = copy
	end
	return out
end

-- T-188 part A: our own body's flash on our graded echo (in time: `layers.sparkle`) of a row with FlashFrames: one pooled
-- Highlight, white, FillTransparency = 1 - (1 - FlashFill) x FlashLimit.intensity for `frames` rendered frames. The
-- perfect spike adds the 1-frame high-contrast rim (outline) on the first frame (GAMEFEEL_CASE_STUDIES rec. 11),
-- never on a normal hit and off under Reduce flashing. nil = no flash. The FlashGate ask is the view's, once per touch
-- (R-224, wantsFlash).
export type OwnFlash = { fill: number, outline: number, frames: number, rimFrames: number }
function SpikeFxModel.ownFlash(
	stage: string,
	tier: FeedbackMath.ImpactTier,
	layers: FeedbackMath.Layers,
	reduced: boolean?
): OwnFlash?
	if stage ~= "echo" or not layers.sparkle or tier.flashFrames <= 0 then
		return nil
	end
	local k = FlashLimit.intensity(reduced)
	local rim = tier.kind == "Spike" and tier.tier == "perfect" and not reduced
	return {
		fill = 1 - (1 - tier.flashFill) * k,
		outline = if rim then 0 else 1,
		frames = tier.flashFrames,
		rimFrames = if rim then 1 else 0,
	}
end

-- R-224: does this touch light a flash at all (a white core in its plan, or our own body's flash)? A core and a body
-- flash on the same frame are one flash to the eye: the view asks FlashGate once per touch when this is true and both
-- use that answer (never a second ask, which MinGap would refuse).
function SpikeFxModel.wantsFlash(view: TouchView?, f: OwnFlash?): boolean
	if f ~= nil then
		return true
	end
	if view then
		for _, e in view.plan do
			if e.layer.Flash then
				return true
			end
		end
	end
	return false
end

-- R-224: the own flash's start time. The echo's handler may run after this frame's RenderStepped (nothing places the
-- remote receive before it), so the view marks the flash pending and the first RenderStepped after it stamps `now`:
-- `elapsed` counts from the frame that draws it. Pending -> `now`; else the stamp kept (`at`, nil = idle).
function SpikeFxModel.flashStart(pending: boolean, at: number?, now: number): number?
	if pending then
		return now
	end
	return at
end

-- T-188 part A: is a flash of `frames` frames (at 60 fps, like every hold) still shown `elapsed` s after it started? Time,
-- not a frame count, so it lasts the same at any fps; half a frame of slack so 60 fps shows exactly `frames` frames.
-- `elapsed` counts from the first RenderStepped after the flash was asked for (R-224, flashStart), so elapsed 0 is a
-- drawn frame.
function SpikeFxModel.flashShown(elapsed: number, frames: number): boolean
	return elapsed == elapsed and frames > 0 and elapsed < (frames - 0.5) / 60
end

-- R-254: our body flash on a Look-drawn own spike rides the touch's ONE FlashGate answer, the kit's (it asks once per
-- play for the Look's white core). `kitAnswer` = FxKitHost.takeFlashAnswer() after kit.play: the kit's answer, or nil
-- when it did not ask. When it did not and `wants` (Reduce flashing on: the kit skips its core, our reduced body flash
-- may still play), the result of ONE `ask()`; else false. Never a second ask after the kit's (FlashLimit's MinGap
-- would refuse it, or grant it late: a second flash).
function SpikeFxModel.lookFlash(kitAnswer: boolean?, wants: boolean, ask: () -> boolean): boolean
	if kitAnswer ~= nil then
		return kitAnswer
	end
	if wants then
		return ask()
	end
	return false
end

-- R-254 item 4: the skipped echo of our Look-drawn predict asks nothing. Only when it comes in the predict's own frame
-- (practice / FxStage publish predict + echo in one call: `now == pending.at`), the predict's body flash was lit and
-- is still pending (not stamped by a RenderStepped yet), it re-requests the body flash with the echo's graded tier
-- (the perfect rim). A later echo (a match) draws nothing: the flash already happened at the contact.
function SpikeFxModel.lookEchoFlash(pending: FxKitOpts.Pending?, now: number, flashPending: boolean): boolean
	return pending ~= nil and pending.lit == true and now == pending.at and flashPending
end

-- R-254 / R-255: the Look's side of one published touch (SpikeFx.spikeLook), pure so the rows run whole sequences
-- with an injected kit and gate. `st` is SpikeFx's state (the last spike predict's entry, whether the Look draws the
-- ball's latest path), updated in place. `io.play()` = kit.play of Looks/Spike (true = the Look drew it, false = it
-- fell back to the rows), `io.take` = FxKitHost.takeFlashAnswer, `io.ask` = FlashGate.tryStart. Returns whether the
-- rows draw this touch (then the rows' R-224 path asks for core + body together, unchanged) and the body flash to
-- request now (nil = none).
export type LookState = { pending: FxKitOpts.Pending?, trail: boolean }
export type LookImp = {
	kind: string,
	stage: string,
	tier: FeedbackMath.ImpactTier,
	layers: FeedbackMath.Layers,
	aimed: boolean, -- v_out has a direction (else the rows: they handle a missing v_out)
	body: boolean, -- our own touch, a character, ImpactEffects on: our body flash may draw
	flashOn: boolean, -- FlashEffects
	reduced: boolean, -- ReduceFlashing
	flashPending: boolean, -- a body flash asked for and not stamped yet (R-224 flashPending)
}
export type LookIO = {
	now: number,
	timeout: number,
	play: () -> boolean,
	take: () -> boolean?,
	ask: () -> boolean,
}
export type LookOut = { rows: boolean, body: OwnFlash? }
function SpikeFxModel.lookTouch(st: LookState, imp: LookImp, io: LookIO): LookOut
	local pending = st.pending
	local route, clear, trail =
		FxKitOpts.route(imp.kind, imp.tier.visible, imp.stage, pending, io.now, io.timeout)
	if clear then
		st.pending = nil
	end
	if trail ~= nil then
		st.trail = trail
	end
	if route == "rows" then
		return { rows = true }
	elseif route == "skip" then
		local f = if imp.body
			then SpikeFxModel.ownFlash(imp.stage, imp.tier, imp.layers, imp.reduced)
			else nil
		if f and SpikeFxModel.lookEchoFlash(pending, io.now, imp.flashPending) then
			return { rows = false, body = f }
		end
		return { rows = false }
	end
	if not imp.aimed then
		st.trail = false
		return { rows = true }
	end
	io.take() -- a stale answer (a play that never read it) must not light this one
	local looked = io.play()
	local answer = io.take()
	st.trail = looked
	if not looked then
		if imp.stage == "predict" then
			st.pending = { at = io.now, look = false }
		end
		return { rows = true }
	end
	-- the play frame is the touch's first frame: the whole layers on its tier (a match predict has no grade: no rim)
	local f = if imp.body
		then SpikeFxModel.ownFlash("echo", imp.tier, FeedbackMath.wholeLayers(), imp.reduced)
		else nil
	local lit = f ~= nil and SpikeFxModel.lookFlash(answer, imp.flashOn, io.ask)
	if imp.stage == "predict" then
		st.pending = { at = io.now, look = true, lit = lit }
	end
	return { rows = false, body = if lit then f else nil }
end

return SpikeFxModel
