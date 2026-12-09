--!strict
-- FxMath (T-194): the pure rules behind the spike + Stillpoint VFX pass 2 (docs/art/vfx/SPIKE_STILLPOINT_VFX.md). No
-- Instances, no clock reads: the views pass the time since the contact / activation. Numbers: Config.Anim.Fx (the
-- recipe's layers) and its TUNE knobs (read through Tune.get at use time).
--
--     local plan = FxMath.plan("Spike", { own = true, impact = true, flash = true, quality = 10 })
--     local fired = FxMath.due(plan, prevT, t)            -- this frame's :Emit calls (each entry exactly once, any fps)
--     local s = FxMath.sizeScale(layer, { own = false, charge = 0.9, dist = 30 }) -- remote: charge ignored (R5)
--     local aligned = FxMath.isAligned(camera.CFrame.LookVector, vOut)  -- -> the ZOffset -8 variant
--
-- Cosmetic, client only: nothing here feeds the sim, so the default hash doesn't move.

local BallSim = require("./BallSim")
local Config = require("./Config")
local Tune = require("./Tune")

local FxMath = {}

export type Key = { number } -- { t, value } or { t, r, g, b }
export type Layer = {
	Name: string,
	Texture: string,
	Flipbook: string,
	Orientation: string,
	Anchor: string,
	Along: string,
	Offset: number,
	EmitAt: number,
	Rate: number?,
	Lifetime: number,
	Count: number,
	Size: { Key },
	Color: { Key },
	Transparency: { Key },
	TransparencyAligned: { Key }?,
	LightEmission: number,
	ZOffset: number,
	Rotation: { number },
	Speed: { number }?,
	SpreadDeg: { number }?,
	Drag: number?,
	ChargeSize: { number }?,
	RemoteSize: number?,
	Comp: boolean?,
	Aligned: boolean?,
	OwnOnly: boolean?,
	Flash: boolean?,
	LowQuality: boolean?,
	Fades: boolean?,
	Scaled: boolean?,
	Locked: boolean?,
	-- T-250 pass 3 (optional)
	RotationFrame: string?, -- "VOut": Rotation = the screen angle of v_out for this viewer + the Rotation jitter
	AxisSign: number?, -- +1 the cell's +x along the ball's screen direction, -1 behind it
	Squash: { Key }?, -- ParticleEmitter.Squash keys
	LifetimeRange: { number }?, -- { min, max } of each particle's lifetime (Lifetime = the nominal value)
	RotSpeed: { number }?, -- T-258 part C slice 3: { min, max } deg/s the quad spins (ParticleEmitter.RotSpeed; nil = 0)
	-- T-270 part C slice 2 (N13)
	Radial: boolean?, -- an aimed quad goes random 0..360 head-on (v_out across the screen < Fx.HeadOnAcross)
	Back: boolean?, -- emitted along -v_out (the N13 ink thrown back against the ball) instead of v_out
	-- A-281 (N13.luau section 7's flecks): { x, y, z } studs/s^2, world (ParticleEmitter.Acceleration; nil = zero)
	Acceleration: { number }?,
}

-- Who is looking and what is switched on. `own` = the local player made this effect (its spike / its Stillpoint);
-- `impact` = the ImpactEffects setting, `flash` = the Flash effects setting, `quality` = SavedQualityLevel (1..10).
export type Viewer = { own: boolean, impact: boolean, flash: boolean, quality: number }

export type Emit = { layer: Layer, at: number, count: number }

-- T-251 slice 2: "Touch" = the touch-only layers (Config.Anim.Fx.Layers.Touch: glints / puffs / dust / linger; not in
-- the recipe), played on the spike's pooled impact rigs.
local KINDS = { Spike = true, Stillpoint = true, Touch = true }

local function fx(): any
	return Config.Anim.Fx
end

-- The recipe's layers for "Spike" / "Stillpoint" (+ T-251's "Touch"), in recipe order (empty for anything else).
function FxMath.layers(kind: string): { Layer }
	if not KINDS[kind] then
		return {}
	end
	return fx().Layers[kind] :: { Layer }
end

function FxMath.layer(kind: string, name: string): Layer?
	for _, l in FxMath.layers(kind) do
		if l.Name == name then
			return l
		end
	end
	return nil
end

-- Per-viewer size compensation: clamp(dist / Ref, 1, Max). Close (or nil / NaN) -> 1.
function FxMath.distanceComp(dist: number?): number
	if dist == nil or dist ~= dist then
		return 1
	end
	return math.clamp(dist / fx().DistanceComp.Ref, 1, math.max(1, Tune.get("Anim.Fx.DistanceComp.Max")))
end

-- The camera looks within AlignedAngle of the ball's outgoing direction (own shoulder camera, a teammate behind,
-- overhead): the ball flies away from this viewer and covers the effect's centre, so its layers use the aligned
-- variant. A ball with no direction (or no camera look) is never aligned.
function FxMath.isAligned(cameraLook: Vector3, vOut: Vector3?): boolean
	if vOut == nil or vOut.Magnitude < 1e-6 or cameraLook.Magnitude < 1e-6 then
		return false
	end
	local cosA = math.clamp(cameraLook.Unit:Dot(vOut.Unit), -1, 1)
	return math.deg(math.acos(cosA)) <= Tune.get("Anim.Fx.AlignedAngle")
end

function FxMath.zOffset(layer: Layer, aligned: boolean): number
	if aligned and layer.Aligned then
		return fx().AlignedZOffset
	end
	return layer.ZOffset
end

function FxMath.transparency(layer: Layer, aligned: boolean): { Key }
	if aligned and layer.Aligned and layer.TransparencyAligned then
		return layer.TransparencyAligned
	end
	return layer.Transparency
end

-- The Spike.Life factor on a layer's lifetimes: 1 for layers that don't fade with it.
local function lifeFactor(layer: Layer): number
	if not layer.Fades then
		return 1
	end
	local burst = FxMath.layer("Spike", "ImpactBurst") :: Layer
	return Tune.get("Anim.Fx.Spike.Life") / burst.Lifetime
end

-- The layer's lifetime: the Fades layers scale with Spike.Life (the burst's own lifetime is Life; the others keep
-- their ratio to it), every other layer keeps the recipe's.
function FxMath.lifetime(layer: Layer): number
	return layer.Lifetime * lifeFactor(layer)
end

-- T-250: the { min, max } particle lifetime (ParticleEmitter.Lifetime): LifetimeRange when the layer has one (pass 3's
-- mixed spark lifetimes), else { lifetime, lifetime }; the Fades layers scaled with Spike.Life like lifetime().
function FxMath.lifetimeRange(layer: Layer): (number, number)
	local r = layer.LifetimeRange
	if not r then
		local l = FxMath.lifetime(layer)
		return l, l
	end
	local k = lifeFactor(layer)
	return r[1] * k, r[2] * k
end

-- How long the layer's longest particle lives (endTime / aliveAt: the budget counts the worst case).
local function longest(layer: Layer): number
	local _, hi = FxMath.lifetimeRange(layer)
	return hi
end

local function isStillpoint(layer: Layer): boolean
	for _, l in FxMath.layers("Stillpoint") do
		if l == layer then
			return true
		end
	end
	return false
end

-- T-196: the spike impact's size multiplier at contact charge `charge` (0..1): lerp(ChargeScale.Min, .Max, charge),
-- clamped; nil / NaN -> Min. Every viewer gets the same value (after contact; R5).
function FxMath.chargeScale(charge: number?): number
	local lo, hi = Tune.get("Anim.Fx.Spike.ChargeScale.Min"), Tune.get("Anim.Fx.Spike.ChargeScale.Max")
	local c = charge or 0
	if c ~= c then
		c = 0
	end
	return lo + (hi - lo) * math.clamp(c, 0, 1)
end

-- T-196: the contact charge of a spike, read back from its launch velocity: the server built it at
-- ballSpeed(lerp(Spike.MinSpeed, Spike.MaxSpeed, charge)) x power (TouchMath.spikeVelocity), so this is the charge
-- the ball's speed shows every client (a tired hitter's power < 1 reads lower, a Zone power > 1 is clamped at 1).
-- nil / no speed -> 0.
function FxMath.contactCharge(vOut: Vector3?): number
	if vOut == nil then
		return 0
	end
	local speed = vOut.Magnitude / BallSim.timeScale()
	local lo, hi = Tune.get("Spike.MinSpeed"), Tune.get("Spike.MaxSpeed")
	if speed ~= speed or hi <= lo then
		return 0
	end
	return math.clamp((speed - lo) / (hi - lo), 0, 1)
end

-- T-196: the Stillpoint release burst's size multiplier (on top of BurstScale and distanceComp).
function FxMath.releaseScale(): number
	return Tune.get("Anim.Fx.Stillpoint.ReleaseBurstScale")
end

-- The multiplier on the layer's Size keys for one viewer. The wind-up's size follows the charge on the hitter's own
-- screen only; everyone else sees RemoteSize whatever the charge (R5: no power leak to opponents). Scaled layers x
-- BurstScale (spike) / RippleScale (Stillpoint), Comp layers x distanceComp(dist). T-196: `mul` (default 1) multiplies
-- the whole thing: the impact's chargeScale, the Stillpoint release's releaseScale.
function FxMath.sizeScale(
	layer: Layer,
	v: { own: boolean, charge: number?, dist: number?, mul: number? }
): number
	local s = 1
	local cs = layer.ChargeSize
	if cs then
		if v.own then
			local c = v.charge or 0
			if c ~= c then
				c = 0
			end
			c = math.clamp(c, 0, 1)
			s = cs[1] + (cs[2] - cs[1]) * c
		else
			s = layer.RemoteSize or cs[1]
		end
	end
	if layer.Scaled then
		s *= if isStillpoint(layer)
			then Tune.get("Anim.Fx.Stillpoint.RippleScale")
			else Tune.get("Anim.Fx.Spike.BurstScale")
	end
	if layer.Comp then
		s *= FxMath.distanceComp(v.dist)
	end
	local mul = v.mul
	if mul ~= nil and mul == mul then
		s *= math.max(0, mul)
	end
	return s
end

-- The own client rewrites the wind-up size at most ChargeWriteRate times a second (nil last = never written: due).
function FxMath.chargeWriteDue(lastWrite: number?, now: number): boolean
	return lastWrite == nil or now - lastWrite >= 1 / fx().Spike.ChargeWriteRate - 1e-9
end

-- Is the layer shown to this viewer? ImpactEffects off -> nothing; Flash layers need the Flash effects toggle;
-- OwnOnly layers only on the maker's screen; at quality <= LowQuality only the LowQuality layers.
function FxMath.shows(layer: Layer, v: Viewer): boolean
	if not v.impact then
		return false
	end
	if layer.Flash and not v.flash then
		return false
	end
	if layer.OwnOnly and not v.own then
		return false
	end
	if v.quality <= fx().LowQuality and not layer.LowQuality then
		return false
	end
	return true
end

-- The one-shot emits of an effect for one viewer (the rate-driven wind-up is separate: FxMath.windupLayers), by
-- time then recipe order. `at` is seconds after the contact / activation.
function FxMath.plan(kind: string, v: Viewer): { Emit }
	local out: { Emit } = {}
	local order: { [Layer]: number } = {}
	for i, l in FxMath.layers(kind) do
		if l.EmitAt >= 0 and not l.Rate and FxMath.shows(l, v) then
			order[l] = i
			table.insert(out, { layer = l, at = l.EmitAt, count = l.Count })
		end
	end
	table.sort(out, function(a, b)
		if a.at ~= b.at then
			return a.at < b.at
		end
		return order[a.layer] < order[b.layer]
	end)
	return out
end

-- T-196: the Stillpoint release burst: the spike's ImpactBurst + ShockRing (when this viewer sees them), both at the
-- moment the ball leaves the freeze (at = 0), in recipe order.
local RELEASE = { ImpactBurst = true, ShockRing = true }

function FxMath.releasePlan(v: Viewer): { Emit }
	local out: { Emit } = {}
	for _, l in FxMath.layers("Spike") do
		if RELEASE[l.Name] and FxMath.shows(l, v) then
			table.insert(out, { layer = l, at = 0, count = l.Count })
		end
	end
	return out
end

-- The wind-up layers (EmitAt < 0) this viewer sees while the spike charges; all of them are cleared at contact.
function FxMath.windupLayers(v: Viewer): { Layer }
	local out: { Layer } = {}
	for _, l in FxMath.layers("Spike") do
		if l.EmitAt < 0 and FxMath.shows(l, v) then
			table.insert(out, l)
		end
	end
	return out
end

-- The plan's emits that fall due in the frame (prev, now]. prev = nil on the first frame (everything at or before now).
-- Stepping any frame rate from the contact fires every emit exactly once, at most one frame after its `at`.
function FxMath.due(plan: { Emit }, prev: number?, now: number): { Emit }
	local out: { Emit } = {}
	for _, e in plan do
		if e.at <= now + 1e-9 and (prev == nil or e.at > prev + 1e-9) then
			table.insert(out, e)
		end
	end
	return out
end

-- When the last particle of the plan dies (s after the contact / activation).
function FxMath.endTime(plan: { Emit }): number
	local t = 0
	for _, e in plan do
		t = math.max(t, e.at + longest(e.layer))
	end
	return t
end

-- Particles of the plan alive at time t (an emit at `at` lives [at, at + lifetime)).
function FxMath.aliveAt(plan: { Emit }, t: number): number
	local n = 0
	for _, e in plan do
		if t >= e.at and t < e.at + longest(e.layer) then
			n += e.count
		end
	end
	return n
end

-- The most wind-up particles alive at once (Rate x Lifetime, rounded up, per rate layer; 1 per static layer).
function FxMath.windupPeak(v: Viewer): number
	local n = 0
	for _, l in FxMath.windupLayers(v) do
		if l.Rate then
			n += math.ceil(l.Rate * l.Lifetime - 1e-9) * l.Count
		else
			n += l.Count
		end
	end
	return n
end

-- Where a layer's emitter sits. Contact layers go back along -vOut (the incoming arm) by Offset, so the burst is
-- behind the ball (T-270: a negative Offset = ahead along v_out, N13's star 2.7 studs in front of the contact); floor layers sit on the floor (floorY + Offset) below the contact / torso; the rest on the anchor.
function FxMath.anchorPos(layer: Layer, anchor: Vector3, vOut: Vector3?, floorY: number): Vector3
	if layer.Along == "Up" then
		return Vector3.new(anchor.X, floorY + layer.Offset, anchor.Z)
	elseif layer.Along == "BackOut" then
		if vOut == nil or vOut.Magnitude < 1e-6 then
			return anchor
		end
		return anchor - vOut.Unit * layer.Offset
	end
	return anchor
end

-- A-273: the direction a layer's emitter points (its attachment's look). A floor-flat ring (Along "Up" +
-- VelocityPerpendicular) looks DOWN (-Y); every other floor layer (the dive's FacingCamera dust) keeps flying up (+Y). A
-- net shape (a block's net-plane ring / sparks) points along the net's normal (+X, the net plane is X = 0); the rest
-- along v_out (+Y without one). A-275 (Q-216's four-combo probe): the ring's VISIBLE face comes from EmissionDirection
-- (FxMath.emitFace), not from this look's sign.
function FxMath.emitDir(layer: Layer, vOut: Vector3?, netShape: boolean): Vector3
	if netShape then
		return Vector3.xAxis
	elseif layer.Along == "Up" then
		return if layer.Orientation == "VelocityPerpendicular" then -Vector3.yAxis else Vector3.yAxis
	elseif vOut and vOut.Magnitude > 1e-6 then
		return if layer.Back then -vOut.Unit else vOut.Unit -- T-270: N13's ink thrown back against the ball
	end
	return Vector3.yAxis
end

-- A-275 (Q-216's four-combo probe on the game's rig): a flat VelocityPerpendicular quad draws face-up only with
-- EmissionDirection Back, whatever the look's sign. So the floor-flat layers (Along "Up" + VelocityPerpendicular: Spike
-- FloorRing, the take-off swirl, Stillpoint SpFloor, the pick ripple) emit Back (they drift up at Speed <= 0.05, i.e.
-- stay on the floor); every other layer Front (along the attachment's look, as before).
function FxMath.emitFace(layer: Layer): "Front" | "Back"
	return if layer.Along == "Up" and layer.Orientation == "VelocityPerpendicular" then "Back" else "Front"
end

-- A-275: write the layer's face on every emitter of this emit. Called on EVERY emit, never once at build time: pooled
-- emitters are shared between looks (the R-237 / R-238 rule). `normalId` = Enum.NormalId (a plain table in the specs).
function FxMath.applyFace(emitters: { any }, layer: Layer, normalId: any)
	local face = normalId[FxMath.emitFace(layer)]
	for _, e in emitters do
		e.EmissionDirection = face
	end
end

-- Unit directions for a hollow cone of n sparks around dir, minDeg..maxDeg off it (Roblox's SpreadAngle has no
-- minimum, so the view fans n child attachments along these). Azimuths evenly spaced; polar angles spread over the
-- range in a shuffled order so no side of the cone is all wide or all narrow. Deterministic.
function FxMath.sparkDirs(dir: Vector3, n: number, minDeg: number, maxDeg: number): { Vector3 }
	local d = if dir.Magnitude < 1e-6 then Vector3.new(0, 1, 0) else dir.Unit
	local ref = if math.abs(d.Y) < 0.9 then Vector3.new(0, 1, 0) else Vector3.new(1, 0, 0)
	local u = d:Cross(ref).Unit
	local w = d:Cross(u).Unit
	local out: { Vector3 } = {}
	for i = 1, n do
		local frac = if n > 1 then ((i - 1) * 3 % n) / (n - 1) else 0.5
		local polar = math.rad(minDeg + (maxDeg - minDeg) * frac)
		local az = 2 * math.pi * (i - 1) / n
		local side = u * math.cos(az) + w * math.sin(az)
		table.insert(out, (d * math.cos(polar) + side * math.sin(polar)).Unit)
	end
	return out
end

-- Value of a { t, value } key list at life fraction f (linear, clamped at the ends).
function FxMath.sample(keys: { Key }, f: number): number
	if f <= keys[1][1] then
		return keys[1][2]
	end
	for i = 2, #keys do
		local a, b = keys[i - 1], keys[i]
		if f <= b[1] then
			local span = b[1] - a[1]
			local k = if span > 0 then (f - a[1]) / span else 1
			return a[2] + (b[2] - a[2]) * k
		end
	end
	return keys[#keys][2]
end

-- The Stillpoint grey grade: the share (0..1) of the freeze's target saturation / darken shown `t` s after the
-- activation, Quad Out over GrayTween (0 = the old snap). `out` = the release: 1 -> 0 over the same time.
function FxMath.grayShare(t: number, out: boolean?): number
	local tween = Tune.get("Anim.Fx.Stillpoint.GrayTween")
	local f = if tween <= 0 then 1 else math.clamp(t / tween, 0, 1)
	local eased = 1 - (1 - f) * (1 - f)
	return if out then 1 - eased else eased
end

-- The spike trail shows on the drawn ball for Trail.Window s after a spike, while the ball is at least
-- Trail.MinSpeed fast. sinceSpike nil = no spike on this path (a new path clears it).
function FxMath.trailOn(sinceSpike: number?, speed: number): boolean
	if sinceSpike == nil or sinceSpike < 0 then
		return false
	end
	return sinceSpike < Tune.get("Anim.Fx.Trail.Window") and speed >= Tune.get("Anim.Fx.Trail.MinSpeed")
end

local function uploaded(tex: { [string]: any }, key: string?): boolean
	local id = if key then tex[key] else nil
	return type(id) == "string" and id ~= ""
end

-- T-250: the Textures key a layer draws: its own once uploaded; until then the uploaded sheet TextureFallback names
-- for it (the pass-3 needles / thin ring play on the pass-2 burst / ring sheets with the pass-3 curves: never blank);
-- nil when neither is uploaded. `textures` (rows only) stands in for Config.Anim.Fx.Textures.
function FxMath.textureKey(layer: Layer, textures: { [string]: any }?): string?
	local tex = textures or fx().Textures
	if uploaded(tex, layer.Texture) then
		return layer.Texture
	end
	local fb = fx().TextureFallback[layer.Texture]
	if uploaded(tex, fb) then
		return fb
	end
	return nil
end

-- T-256 part C item 3: the pass-5 sheet (a Textures key) that `layerName` draws on a touch of row table `rows`, row
-- `tier` (Config.Anim.Fx.Sheets.Touch), once uploaded and laid out; nil = the layer's own sheet (none named, "" not
-- uploaded yet, or no Layout entry). `sheets` / `textures` (rows only) stand in for Config's.
function FxMath.touchSheet(
	rows: string,
	tier: string,
	layerName: string,
	sheets: { [string]: any }?,
	textures: { [string]: any }?
): string?
	local s = sheets or fx().Sheets
	local byRow = s.Touch[rows]
	local byTier = if type(byRow) == "table" then byRow[tier] else nil
	local key = if type(byTier) == "table" then byTier[layerName] else nil
	if type(key) ~= "string" or s.Layout[key] == nil or not uploaded(textures or fx().Textures, key) then
		return nil
	end
	return key
end

-- T-256 part C item 3: how a sheet is laid out (Config.Anim.Fx.Sheets.Layout); a sheet with no entry (the recipe's own
-- sheets) = nil.
-- T-258 part C slice 1: OwnCore = the painted star carries its own white core and halo (the touch drops the ImpactCore
-- quad, SpikeFxModel.touchView).
export type SheetLayout = { Flipbook: string, Mode: string, Rotation: { number }?, OwnCore: boolean? }
function FxMath.sheetLayout(key: string, sheets: { [string]: any }?): SheetLayout?
	return (sheets or fx().Sheets).Layout[key]
end

-- T-258 part C slice 1 (pass5/motion_v2.json): a layer as one touch draws it. Config.Anim.Fx.Sheets.Look[rows][layer
-- name] lists the fields that touch replaces (Size, Rotation, Offset, ZOffset, Aligned, SpreadDeg, Speed, Drag,
-- LifetimeRange, Lifetime, Squash, Transparency, LightEmission, Orientation, A-281's Acceleration); its Remote sub-table replaces them again for
-- every other viewer (`own` false). No look = the layer itself. The merged layer is cached per (rows, name, own) and
-- keeps the layer's Name (the rig's emitters are found by it). `sheets` (rows only) stands in for Config's.
local lookCache: { [string]: Layer } = {}
function FxMath.touchLook(rows: string, layer: Layer, own: boolean, sheets: { [string]: any }?): Layer
	local s = sheets or fx().Sheets
	local byRow = if type(s.Look) == "table" then s.Look[rows] else nil
	local look = if type(byRow) == "table" then byRow[layer.Name] else nil
	if type(look) ~= "table" then
		return layer
	end
	local key = `{rows}|{layer.Name}|{own}`
	local hit = if sheets == nil then lookCache[key] else nil
	if hit and hit.Name == layer.Name then
		return hit
	end
	local out = table.clone(layer) :: any
	for k, val in look do
		if k ~= "Remote" then
			out[k] = val
		end
	end
	if not own and type(look.Remote) == "table" then
		for k, val in look.Remote do
			out[k] = val
		end
	end
	out.Name = layer.Name
	if sheets == nil then
		lookCache[key] = out
	end
	return out :: Layer
end

-- Every layer of the kind has a sheet to draw (its own or the fallback): until then the views keep today's puff.
function FxMath.texturesReady(kind: string, textures: { [string]: any }?): boolean
	local layers = FxMath.layers(kind)
	if #layers == 0 then
		return false
	end
	for _, l in layers do
		if FxMath.textureKey(l, textures) == nil then
			return false
		end
	end
	return true
end

-- T-250: the counter-clockwise screen angle (degrees, -180..180; screen-right 0, screen-up +90) of a ball leaving
-- `contact` along `vOut`, as the camera at `camera` sees it (perspective: the contact's and a point 0.5 stud along
-- v_out's projections). nil when there's no direction on screen (no v_out, the ball going straight along the view
-- line, or the contact behind the camera).
function FxMath.screenAngle(camera: CFrame, contact: Vector3, vOut: Vector3?): number?
	if vOut == nil or vOut.Magnitude < 1e-6 then
		return nil
	end
	local right, up, look = camera.RightVector, camera.UpVector, camera.LookVector
	local function project(p: Vector3): (number, number, number)
		local d = p - camera.Position
		return d:Dot(right), d:Dot(up), d:Dot(look)
	end
	local x0, y0, z0 = project(contact)
	local x1, y1, z1 = project(contact + vOut.Unit * 0.5)
	if z0 <= 1e-3 or z1 <= 1e-3 then
		return nil
	end
	local dx, dy = x1 / z1 - x0 / z0, y1 / z1 - y0 / z0
	if math.sqrt(dx * dx + dy * dy) < 1e-6 then
		return nil
	end
	return math.deg(math.atan2(dy, dx))
end

-- T-270 (N13 rule 2.11, the prototype's dScr): how much of v_out lies across the camera's screen: |(d . right, d . up)|
-- for d = v_out's unit (1 = side-on, 0 = straight at or away from the camera). nil without a v_out.
function FxMath.screenAcross(camera: CFrame, vOut: Vector3?): number?
	if vOut == nil or vOut.Magnitude < 1e-6 then
		return nil
	end
	local d = vOut.Unit
	local x, y = d:Dot(camera.RightVector), d:Dot(camera.UpVector)
	return math.sqrt(x * x + y * y)
end

-- T-250: a layer's ParticleEmitter.Rotation { min, max } for one viewer. RotationFrame "VOut" with a screen angle:
-- the angle (+180 when AxisSign < 0: the needles trail behind the ball) in Rotation's sense (RotationSense), plus the
-- layer's Rotation range as jitter. Any other layer, or no angle: the layer's Rotation range.
-- A-270 (3): the screen angle only on a FacingCamera quad (a VelocityPerpendicular ring turns in its own plane around
-- v_out: a screen angle means nothing there; it keeps its range as plain jitter).
-- T-270: a Radial layer seen head-on (`across` < Fx.HeadOnAcross: the ball comes at / goes away from the camera) has no
-- screen direction: random 0..360. `across` nil = not measured (aimed as before).
function FxMath.burstRotation(layer: Layer, angle: number?, across: number?): { number }
	local r = layer.Rotation
	if layer.RotationFrame ~= "VOut" or layer.Orientation ~= "FacingCamera" then
		return { r[1], r[2] }
	end
	if layer.Radial and across ~= nil and across == across and across < fx().HeadOnAcross then
		return { 0, 360 }
	end
	if angle == nil or angle ~= angle then
		return { r[1], r[2] }
	end
	local a = angle + (if (layer.AxisSign or 1) < 0 then 180 else 0)
	local base = fx().RotationSense * a
	return { base + r[1], base + r[2] }
end

-- R-253 (flash safety, PROCESS.md §5 rule 14: anything that rides the ball fades near a camera the ball flies at): the
-- opacity factor of a ball-riding ribbon whose drawn points are `points` (oldest first), seen from `camPos`:
-- clamp((dMin - near) / span, 0, 1), dMin = the smallest distance from camPos to the polyline through the points
-- (point-to-segment, so a segment passing the lens between two far points still fades). 0 = hidden, 1 = as authored;
-- an empty list -> 1. A `Trail` keeps its segments for Lifetime after the ball moves on, so the ball's own distance is
-- not enough. The spike trail (SpikeFx) uses it; T-270's beam ribbon must reuse it for the same rule.
function FxMath.trailNearFade(points: { Vector3 }, camPos: Vector3, near: number, span: number): number
	local n = #points
	if n == 0 then
		return 1
	end
	local best = (points[1] - camPos).Magnitude
	for i = 2, n do
		local a, b = points[i - 1], points[i]
		local ab = b - a
		local len2 = ab:Dot(ab)
		local t = if len2 > 1e-12 then math.clamp((camPos - a):Dot(ab) / len2, 0, 1) else 0
		local d = (a + ab * t - camPos).Magnitude
		if d < best then
			best = d
		end
	end
	if span <= 0 then
		return if best > near then 1 else 0
	end
	return math.clamp((best - near) / span, 0, 1)
end

-- R-253: the ribbon's point buffer (the drawn ball's positions, oldest first, with their GameClock.localNow stamps):
-- append this frame's position and drop every point older than `life` s (the trail's Lifetime: its segments are gone).
function FxMath.trailKeep(points: { Vector3 }, stamps: { number }, pos: Vector3, now: number, life: number)
	table.insert(points, pos)
	table.insert(stamps, now)
	local drop = 0
	for i = 1, #stamps do
		if now - stamps[i] > life then
			drop = i
		else
			break
		end
	end
	if drop > 0 then
		local n = #stamps
		table.move(points, drop + 1, n, 1)
		table.move(stamps, drop + 1, n, 1)
		for i = n - drop + 1, n do
			points[i] = nil
			stamps[i] = nil
		end
	end
end

-- R-253: rebuild the faded transparency only when the factor moved by more than Step since the last build, or reached
-- an end (1 = the base sequence again, 0 = fully hidden). `last` nil = nothing built yet (the base is showing = 1).
function FxMath.nearFadeDue(last: number?, f: number, step: number): boolean
	local was = last or 1
	if f == was then
		return false
	end
	return f >= 1 or f <= 0 or math.abs(f - was) > step
end

-- R-253: the transparency keys of a ribbon at fade factor f ({ t, a } -> { t, 1 - (1 - a) * f }).
function FxMath.nearFadeKeys(keys: { Key }, f: number): { Key }
	local out = {}
	for _, k in keys do
		table.insert(out, { k[1], 1 - (1 - k[2]) * f })
	end
	return out
end

return FxMath
