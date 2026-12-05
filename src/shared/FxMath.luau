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
}

-- Who is looking and what is switched on. `own` = the local player made this effect (its spike / its Stillpoint);
-- `impact` = the ImpactEffects setting, `flash` = the Flash effects setting, `quality` = SavedQualityLevel (1..10).
export type Viewer = { own: boolean, impact: boolean, flash: boolean, quality: number }

export type Emit = { layer: Layer, at: number, count: number }

local KINDS = { Spike = true, Stillpoint = true }

local function fx(): any
	return Config.Anim.Fx
end

-- The recipe's layers for "Spike" / "Stillpoint", in recipe order (empty for anything else).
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

-- The layer's lifetime: the Fades layers scale with Spike.Life (the burst's own lifetime is Life; the others keep
-- their ratio to it), every other layer keeps the recipe's.
function FxMath.lifetime(layer: Layer): number
	if not layer.Fades then
		return layer.Lifetime
	end
	local burst = FxMath.layer("Spike", "ImpactBurst") :: Layer
	return layer.Lifetime * Tune.get("Anim.Fx.Spike.Life") / burst.Lifetime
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
		t = math.max(t, e.at + FxMath.lifetime(e.layer))
	end
	return t
end

-- Particles of the plan alive at time t (an emit at `at` lives [at, at + lifetime)).
function FxMath.aliveAt(plan: { Emit }, t: number): number
	local n = 0
	for _, e in plan do
		if t >= e.at and t < e.at + FxMath.lifetime(e.layer) then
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
-- behind the ball; floor layers sit on the floor (floorY + Offset) below the contact / torso; the rest on the anchor.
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

-- A Textures entry is set (an uploaded id): until all of a kind's textures are, the views keep today's puff.
function FxMath.texturesReady(kind: string): boolean
	local tex = fx().Textures
	local layers = FxMath.layers(kind)
	if #layers == 0 then
		return false
	end
	for _, l in layers do
		local id = tex[l.Texture]
		if type(id) ~= "string" or id == "" then
			return false
		end
	end
	return true
end

return FxMath
